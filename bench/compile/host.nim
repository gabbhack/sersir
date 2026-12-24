## Linux host operations. Export committed trees, never time checkout or setup.
import common, options, std/[monotimes, osproc]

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

proc invoke*(dir, log: string; args: Strings; timeout = 240): tuple[text: string; ns: int] {.raises.} =
  ## Isolate nested host caches. Keep filesystem setup and log writes outside the timer.
  let cmd = @["XDG_CACHE_HOME=" & dir / "xdg", "timeout", $timeout] & args
  let start = getMonoTime().ticks
  let child = startProcess("env", workingDir = dir, args = cmd, options = {poUsePath, poStdErrToStdOut})
  let (lines, status) = child.readLines()
  child.close()
  let elapsed = getMonoTime().ticks - start
  let text = lines.join("\n")
  if log.len > 0: writeFile(log, text & "\n")
  require status == 0, log & " exit " & $status & "\n" & text.substr(0, 1500)
  result = (text, int(elapsed))
