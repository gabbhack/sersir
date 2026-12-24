## Linux host operations. Export committed trees, never time checkout or setup.
import common, options, std/[monotimes, osproc, strtabs]
import std/posix/[epoll, posix]

type Versions* = OrderedTable[string, Fields]
const RefNames = ["core-ref", "json-ref", "msgpack-ref"]

proc mkdir*(path: string; fresh = false) {.raises.} =
  if fresh:
    let parent = path.parentDir
    if parent.len > 0: discard command(["mkdir", "-p", "--", parent])
    discard command(["mkdir", "--", path])
  else: discard command(["mkdir", "-p", "--", path])

proc root(cfg: Options; name: string): string {.raises.} =
  let core = here().parentDir.parentDir
  let path = if name == "sersir": core else: core.parentDir / name
  result = absolutePath(cfg.opt(name.replace('_', '-'), path))

proc commit*(cfg: Options; name, revision: string): string {.raises.} =
  result = command(["git", "-C", root(cfg, name), "rev-parse", "--verify", "--end-of-options", revision & "^{commit}"])
  require result.isHex(40), "Expected a commit: " & revision

proc versions*(cfg: Options; defaults = Pins): Versions {.raises.} =
  let memory = cfg.action == "memory"
  let paired = cfg.flag("paired") or cfg.action == "runtime"
  let base = if memory: "base-core-ref" else: "base-ref"
  require not cfg.flag(base) or paired, "Base refs require --paired"
  if cfg.flag("base-json-ref") or cfg.flag("base-msgpack-ref"):
    require paired and (memory or (cfg.flag(base) and cfg.flag("base-json-ref") and cfg.flag("base-msgpack-ref"))),
      "Specify all three baseline refs for a paired protocol comparison"
  require not cfg.flag("layouts") or paired, "--layouts requires --paired"
  var old, current: Fields = default(Fields)
  for i, repo in Repos:
    let fallback = if i == 0 and cfg.action == "runtime": "HEAD" else: defaults[i]
    current[repo] = commit(cfg, repo, cfg.opt(RefNames[i], fallback))
    if paired:
      let key = if i == 0: base else: "base-" & RefNames[i]
      if not memory and i != 0 and not cfg.flag(key): old[repo] = current[repo]
      else: old[repo] = commit(cfg, repo, cfg.opt(key, defaults[i]))
  result = default(Versions)
  if paired:
    result["before"] = old
    result["after"] = current
    if cfg.flag("layouts"): result["layouts"] = current
  else: result["single"] = current

func versionText*(versions: Versions): string =
  var pairs = default(Fields)
  for name, pins in versions: pairs[name] = quoted(pins)
  result = objectText(pairs)

proc exportSources*(cfg: Options; dir: string; pins: Fields; bench = false) {.raises.} =
  for repo, pin in pins:
    mkdir(dir / repo)
    let archive = dir / "source.tar"
    var args = @["git", "-C", root(cfg, repo), "archive", "--output=" & archive, pin, "src", "tests"]
    if bench: args.add "bench"
    discard command(args)
    discard command(["tar", "-xf", archive, "-C", dir / repo])
    discard command(["rm", "--", archive])

proc compiler*(): string {.raises.} =
  let exe = findExe(getEnv("NIMONY", "nimony"))
  require exe.len > 0, "Set NIMONY or put nimony on PATH"
  result = command(["realpath", "--", exe])
  let root = result.parentDir.parentDir
  require command(["git", "-C", root, "rev-parse", "HEAD"]) == Revision, "Set NIMONY to bin/nimony from " & Revision
  discard command(["git", "-C", root, "diff", "--exit-code", "--quiet", "HEAD", "--", "lib", "src"])
  require fileExists(root / "bin/validator"), "Build validator first (bin/hastur build all)"

proc digest*(file: string): string {.raises.} =
  result = command(["sha256sum", "--", file]).splitWhitespace()[0]
  require result.isHex(64), "Missing hash: " & file

proc hashes*(dir, pattern: string; prefix = ""): Fields {.raises.} =
  result = default(Fields)
  var files: Strings = @[]
  for file in walkFiles(dir / pattern): files.add file
  files.sort()
  for file in files: result[prefix & file.extractFilename] = digest(file)

proc affinity*(): Strings {.raises.} =
  result = @[]
  for line in readFile("/proc/self/status").splitLines():
    if line.startsWith("Cpus_allowed_list:"):
      for span in line.splitWhitespace()[1].split(','):
        let ends = span.split('-')
        for cpu in integer(ends[0]) .. integer(ends[^1]): result.add $cpu
  require result.len > 0, "No CPU affinity information"

proc taskset*(cfg: Options): Strings {.raises.} =
  result = @[]
  if cfg.flag("cpu"):
    require cfg.opt("cpu") in affinity(), "CPU not available"
    result = @["taskset", "-c", cfg.opt("cpu")]

proc metadata*(exe: string): Fields {.raises.} =
  result = default(Fields)
  result["date"] = escapeJson(command(["date", "--iso-8601=ns"]))
  result["system"] = escapeJson(command(["uname", "-srm"]))
  for line in readFile("/proc/cpuinfo").splitLines():
    if line.startsWith("model name"):
      result["cpu"] = escapeJson(line.split(':', 1)[1].strip())
      break
  let cpus = affinity()
  result["cpus"] = $cpus.len
  result["affinity"] = arrayText(cpus)
  result["nimony"] = escapeJson(Revision)
  result["compiler"] = escapeJson(command([exe, "--version"]))
  result["binaries"] = quoted(hashes(exe.parentDir, "*"))
  result["cc"] = escapeJson(command(["cc", "--version"]).splitLines()[0])

proc remaining(deadline: int64): int =
  let ns = deadline - getMonoTime().ticks
  result = if ns <= 0: 0 else: int((ns + 999_999) div 1_000_000)

proc drain(child: Process; poller: cint; deadline: int64; text: var string): bool {.raises.} =
  ## Read chunks, not lines: even a partial line or a full pipe must not block
  ## the deadline. EPOLLHUP still wakes us to read the final bytes and EOF.
  let fd = cint(child.outputHandle)
  var event = EpollEvent(events: EPOLLIN)
  require epoll_ctl(poller, EPOLL_CTL_ADD, fd, addr event) == 0, "Cannot monitor child output"
  var buf = default(array[16384, char])
  while true:
    let ms = remaining(deadline)
    if ms == 0: return false
    let ready = pcall(epoll_wait(poller, addr event, 1, cint(ms)))
    if ready == -EINTR: continue
    require ready >= 0, "epoll_wait failed"
    if ready == 0: return false
    let n = pcall(posix.read(fd, addr buf[0], buf.len))
    if n == -EINTR: continue
    require n >= 0, "Cannot read child output"
    if n == 0: return true
    text.add buf.toOpenArray(0, int(n) - 1)

proc invoke*(dir, log: string; args: Strings; timeout = 240): tuple[text: string; ns: int] {.raises.} =
  ## Start the target directly. On Linux poDaemon creates a new process group
  ## so a timeout can also stop compiler workers that inherited the pipe.
  var env = newStringTable(modeCaseSensitive)
  for key, value in envPairs(): env[key] = value
  env["XDG_CACHE_HOME"] = dir / "xdg"
  let argv = args[1 .. ^1]
  let poller = epoll_create1(O_CLOEXEC)
  require poller >= 0, "Cannot create epoll instance"
  defer: discard posix.close(poller)
  var text = ""
  let start = getMonoTime().ticks
  let child = startProcess(args[0], workingDir = dir, args = argv, env = env,
    options = {poUsePath, poStdErrToStdOut, poDaemon})
  var reaped = false
  defer:
    if not reaped:
      discard posix.kill(Pid(-child.processID), SIGKILL)
      discard child.waitForExit()
    child.close()
  let deadline = start + int64(timeout) * 1_000_000_000
  let eof = child.drain(poller, deadline, text)
  if not eof: discard posix.kill(Pid(-child.processID), SIGKILL)
  # A child can close both streams without exiting. Bound that wait as well.
  let status = child.waitForExit(remaining(deadline))
  # waitForExit kills only the leader if the streams closed early.
  let finish = getMonoTime().ticks
  reaped = true
  if eof and finish >= deadline: discard posix.kill(Pid(-child.processID), SIGKILL)
  if log.len > 0: writeFile(log, text)
  require eof and finish < deadline, args[0] & " timed out after " & $timeout & "s: " & log
  require status == 0, log & " exit " & $status & "\n" & text.substr(0, 1500)
  if text.endsWith('\n'): text.setLen(text.len - 1)
  result = (text, int(finish - start))
