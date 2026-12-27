## S17: 3 isolated Pnak installs + 4th combined 3-adapter install + bad-pin control (A42, A70).
## Uses isolated bare git remotes (default: unique per-run temp dir; --remotes-dir DIR
## canonicalizes DIR immediately, creates and cleans up only a temporary subdir inside DIR
## without touching pre-existing contents) and GIT_CONFIG_GLOBAL insteadOf mapping so Pnak
## resolves standard GitHub URLs offline with ZERO --path overrides and ZERO sibling checkouts.
##
## By default (real-pins mode), verifies the EXACT unmodified adapter SHAs and real *.nimble
## core pins without rewriting manifests or creating synthetic commits.
## Pass --rewrite-pins ONLY for unpinned WIP testing before Stage A pinning.
import std/[cmdline, envvars, os, osproc, strtabs, strutils, syncio]
from std/dirs import createDir, removeDir, walkDir
from std/files import copyFile
from std/paths import path

const
  Usage = "usage: pnak_matrix [sersir] <sersir_json> <sersir_msgpack> <sersir_postcard> " &
    "[--remotes-dir DIR] [--log-dir DIR] [--rewrite-pins]"

func shell(args: openArray[string]): string =
  result = ""
  for a in args:
    if result.len > 0: result.add ' '
    result.add quoteShellPosix(a)

func isHex(s: string; width: int): bool =
  if s.len != width: return false
  for c in s:
    if c notin {'0'..'9', 'a'..'f'}: return false
  result = true

var
  problem {.threadvar.}: string
  exitCode {.threadvar.}: int

proc logLine(msg: string) =
  echo msg
  flushFile(stdout)

proc fail(msg: string; code = 1) {.raises, noreturn.} =
  problem = msg
  exitCode = code
  raise ErrorCode.ValueError

proc usage() {.raises, noreturn.} =
  fail(Usage, 2)

proc mkTempDir(tmpl = ""): string {.raises.} =
  let cmd = if tmpl.len > 0: shell(["mktemp", "-d", tmpl]) else: "mktemp -d"
  let (output, code) = execCmdEx(cmd)
  if code != 0: fail("pnak_matrix: mktemp -d failed: " & output.strip())
  result = output.strip()

proc runOk(args: openArray[string]; cwd = ""; env: nil StringTableRef = nil): string {.raises.} =
  let (output, code) = execCmdEx(shell(args), env = env, workingDir = cwd)
  if code != 0:
    fail("pnak_matrix: command failed (" & args.join(" ") & "):\n" & output)
  result = output.strip()

proc gitOut(repo: string; args: openArray[string]): string {.raises.} =
  var full = @["git", "-C", repo]
  for a in args: full.add a
  result = runOk(full)

proc gitTry(repo: string; args: openArray[string]): (string, int) {.raises.} =
  var full = @["git", "-C", repo]
  for a in args: full.add a
  result = execCmdEx(shell(full))

proc envWith(pairs: openArray[(string, string)]): StringTableRef {.raises.} =
  result = newStringTable(modeCaseSensitive)
  for k, v in envPairs():
    result[k] = v
  for (k, v) in pairs:
    result[k] = v

proc extractNimbleCoreSha(nimblePath: string): string {.raises.} =
  let text = readFile(nimblePath)
  const Needle = "sersir#"
  for line in text.splitLines():
    let pos = line.find(Needle)
    if pos >= 0 and pos + Needle.len + 40 <= line.len:
      let sha = line[pos + Needle.len ..< pos + Needle.len + 40]
      if isHex(sha, 40): return sha
  result = ""

proc replaceNimblePin(path, newSha: string) {.raises.} =
  let text = readFile(path)
  let oldSha = extractNimbleCoreSha(path)
  if oldSha.len == 40:
    writeFile(path, text.replace("sersir#" & oldSha, "sersir#" & newSha))

proc saveLog(logDir, name, srcFile: string) {.raises.} =
  if logDir.len > 0 and fileExists(srcFile):
    copyFile(path(srcFile), path(logDir / name))

proc countSubdirs(dir: string): int {.raises.} =
  result = 0
  for kind, _ in walkDir(path(dir)):
    if kind == pcDir: inc result

proc stageAdapterRewrite(tmp, remotes, name, src, pinCore, outRef: string): string {.raises.} =
  let workDir = tmp / ("stage_" & name & "_" & outRef)
  discard runOk(["git", "clone", "-q", src, workDir])
  replaceNimblePin(workDir / (name & ".nimble"), pinCore)
  if gitOut(workDir, ["status", "--porcelain"]).len > 0:
    discard gitOut(workDir, ["add", name & ".nimble"])
    discard gitOut(workDir, ["commit", "-q", "-m", "S17: pin local core candidate for Pnak verification"])
  let bare = remotes / (name & ".git")
  if not dirExists(bare):
    discard runOk(["git", "init", "--bare", "-q", bare])
  discard gitOut(workDir, ["push", "-q", bare, "HEAD:refs/heads/" & outRef])
  result = gitOut(workDir, ["rev-parse", "HEAD"])

proc stageAdapterReal(remotes, name, src, sha: string): string {.raises.} =
  let bare = remotes / (name & ".git")
  discard runOk(["git", "clone", "--bare", "-q", src, bare])
  discard gitTry(bare, ["symbolic-ref", "HEAD", "refs/heads/candidate"])
  discard gitOut(bare, ["update-ref", "refs/heads/candidate", sha])
  result = sha

proc resolveCompiler(): string {.raises.} =
  let raw = getEnv("NIMONY", "nimony")
  let found = if raw.contains('/'): raw else: findExe(raw)
  if found.len == 0: fail("pnak_matrix: compiler not found: " & raw)
  result = runOk(["realpath", found])

proc runIsolated(tmp, logDir, compiler, pnak, gitconfig, expectedCoreSha,
    adapter, adapterSha, adapterRepo: string; needCounted: bool) {.raises.} =
  let cdir = tmp / ("consumer_" & adapter)
  createDir(path(cdir))
  writeFile(cdir / "app.nimble", "requires \"https://github.com/gabbhack/" & adapter & "#" & adapterSha & "\"\n")

  let pnakEnv = envWith([("GIT_CONFIG_GLOBAL", gitconfig)])
  let (pinOut, pinCode) = execCmdEx(shell([pnak, "pin", "app.nimble"]), env = pnakEnv, workingDir = cdir)
  let (fetchOut, fetchCode) =
    if pinCode == 0: execCmdEx(shell([pnak, "fetch"]), env = pnakEnv, workingDir = cdir)
    else: ("", pinCode)
  let pnakLogFile = tmp / (adapter & "_pnak.log")
  writeFile(pnakLogFile, pinOut & fetchOut)
  if pinCode != 0 or fetchCode != 0:
    fail("FAIL " & adapter & " pnak:\n" & pinOut & fetchOut)

  let actualCore = gitOut(cdir / "deps/sersir", ["rev-parse", "HEAD"])
  let actualAdapter = gitOut(cdir / ("deps/" & adapter), ["rev-parse", "HEAD"])
  if actualCore != expectedCoreSha:
    fail("FAIL " & adapter & ": core SHA mismatch expected=" & expectedCoreSha & " actual=" & actualCore)
  if actualAdapter != adapterSha:
    fail("FAIL " & adapter & ": adapter SHA mismatch expected=" & adapterSha & " actual=" & actualAdapter)
  let depCount = countSubdirs(cdir / "deps")
  if depCount != 2:
    fail("FAIL " & adapter & ": expected 2 deps (sersir + " & adapter & "), got " & $depCount)

  copyFile(path(adapterRepo / "tests/installed.nim"), path(cdir / "installed.nim"))
  if needCounted:
    copyFile(path(adapterRepo / "bench/counted.nim"), path(cdir / "counted.nim"))

  # Zero --path flags: must resolve solely through Pnak's nimony.paths.
  var runLog = ""
  for backend in ["c", "n"]:
    let args =
      if needCounted:
        @[compiler, "--silentMake", backend, "-r", "-d:release", "-d:nimTypeNames",
          "--mm:./counted.nim", "installed.nim"]
      else:
        @[compiler, "--silentMake", backend, "-r", "-d:release", "installed.nim"]
    let (outStr, code) = execCmdEx(shell(args), workingDir = cdir)
    runLog.add outStr
    if code != 0:
      writeFile(tmp / (adapter & "_run.log"), runLog)
      fail("FAIL " & adapter & " (" & backend & "):\n" & runLog)

  let runLogFile = tmp / (adapter & "_run.log")
  writeFile(runLogFile, runLog)
  saveLog(logDir, adapter & ".pnak.nif", cdir / "pnak.nif")
  saveLog(logDir, adapter & ".nimony.paths", cdir / "nimony.paths")
  saveLog(logDir, adapter & ".pnak.log", pnakLogFile)
  saveLog(logDir, adapter & ".run.log", runLogFile)
  logLine("isolated consumer OK: " & adapter & " core=" & actualCore & " adapter=" & actualAdapter &
    " (c & n, no --path)")

proc main() {.raises.} =
  let initialCwd = getCurrentDir()
  let args = commandLineParams()
  var pos: seq[string] = @[]
  var remotesArg = ""
  var logDirArg = ""
  var rewritePins = false

  var i = 0
  while i < args.len:
    case args[i]
    of "--remotes-dir":
      inc i
      if i >= args.len: usage()
      remotesArg = args[i]
      inc i
    of "--log-dir":
      inc i
      if i >= args.len: usage()
      logDirArg = args[i]
      inc i
    of "--rewrite-pins":
      rewritePins = true
      inc i
    of "-h", "--help":
      usage()
    else:
      if args[i].startsWith("-"):
        fail("unknown option: " & args[i], 2)
      pos.add args[i]
      inc i

  var coreRaw, jsonRaw, mpRaw, pcRaw: string
  if pos.len == 3:
    coreRaw = getEnv("SERSIR", ".")
    jsonRaw = pos[0]
    mpRaw = pos[1]
    pcRaw = pos[2]
  elif pos.len == 4:
    coreRaw = pos[0]
    jsonRaw = pos[1]
    mpRaw = pos[2]
    pcRaw = pos[3]
  else:
    usage()

  # Canonicalize all caller paths immediately against initialCwd (fixes #5).
  let core = runOk(["realpath", absolutePath(coreRaw, initialCwd)])
  let json = runOk(["realpath", absolutePath(jsonRaw, initialCwd)])
  let mp = runOk(["realpath", absolutePath(mpRaw, initialCwd)])
  let pc = runOk(["realpath", absolutePath(pcRaw, initialCwd)])
  let logDir = if logDirArg.len > 0: absolutePath(logDirArg, initialCwd) else: ""
  let remotesBase = if remotesArg.len > 0: absolutePath(remotesArg, initialCwd) else: ""

  let compiler = resolveCompiler()
  let pnak = parentDir(compiler) / "pnak"

  let tmp = mkTempDir()
  var remotes = ""
  defer:
    if dirExists(tmp): removeDir(path(tmp))
    if remotesBase.len > 0 and remotes.len > 0 and dirExists(remotes):
      removeDir(path(remotes))

  if remotesBase.len > 0:
    createDir(path(remotesBase))
    remotes = mkTempDir(remotesBase / "pnak-remotes.XXXXXX")
  else:
    remotes = tmp / "remotes"
    createDir(path(remotes))

  if logDir.len > 0:
    createDir(path(logDir))

  # 1. Determine expected core SHA and stage bare mirrors without modifying source repos.
  let coreHeadSha = gitOut(core, ["rev-parse", "HEAD"])
  let jsonSrcSha = gitOut(json, ["rev-parse", "HEAD"])
  let mpSrcSha = gitOut(mp, ["rev-parse", "HEAD"])
  let pcSrcSha = gitOut(pc, ["rev-parse", "HEAD"])

  let sersirBare = remotes / "sersir.git"
  discard runOk(["git", "clone", "--bare", "-q", core, sersirBare])
  discard gitTry(sersirBare, ["symbolic-ref", "HEAD", "refs/heads/candidate"])
  discard gitOut(sersirBare, ["update-ref", "refs/heads/candidate", coreHeadSha])

  var expectedCoreSha, jsonPinSha, mpPinSha, pcPinSha: string
  if not rewritePins:
    let jPin = extractNimbleCoreSha(json / "sersir_json.nimble")
    let mPin = extractNimbleCoreSha(mp / "sersir_msgpack.nimble")
    let pPin = extractNimbleCoreSha(pc / "sersir_postcard.nimble")
    if jPin.len == 0 or jPin != mPin or jPin != pPin:
      fail("FAIL real-pins: adapter *.nimble core pins do not match (json=" & jPin & " msgpack=" & mPin &
        " postcard=" & pPin & "); pass --rewrite-pins only for unpinned WIP")
    if jPin != coreHeadSha:
      let (_, ancCode) = gitTry(core, ["merge-base", "--is-ancestor", jPin, coreHeadSha])
      if ancCode != 0:
        fail("FAIL real-pins: adapter core pin " & jPin & " is not an ancestor of sersir HEAD " & coreHeadSha &
          "; pass --rewrite-pins only for unpinned WIP")
      let changed = gitOut(core, ["diff", "--name-only", jPin, coreHeadSha])
      if changed != ".github/workflows/ci.yml":
        fail("FAIL real-pins: non-CI files (" & changed & ") changed between pinned core " & jPin &
          " and HEAD " & coreHeadSha & "; pass --rewrite-pins only for unpinned WIP")
    expectedCoreSha = jPin
    jsonPinSha = stageAdapterReal(remotes, "sersir_json", json, jsonSrcSha)
    mpPinSha = stageAdapterReal(remotes, "sersir_msgpack", mp, mpSrcSha)
    pcPinSha = stageAdapterReal(remotes, "sersir_postcard", pc, pcSrcSha)
    logLine("mode=real-pins (unmodified adapter SHAs, core_pin=" & expectedCoreSha &
      ", core_head=" & coreHeadSha & ")")
  else:
    expectedCoreSha = coreHeadSha
    jsonPinSha = stageAdapterRewrite(tmp, remotes, "sersir_json", json, expectedCoreSha, "candidate")
    mpPinSha = stageAdapterRewrite(tmp, remotes, "sersir_msgpack", mp, expectedCoreSha, "candidate")
    pcPinSha = stageAdapterRewrite(tmp, remotes, "sersir_postcard", pc, expectedCoreSha, "candidate")
    logLine("mode=rewrite-pins (explicit synthetic staging for unpinned WIP, core=" & expectedCoreSha & ")")

  # Checkout a read-only SERSIR reference at expectedCoreSha for direct adapter tests/pnak.sh.
  let coreExpectedDir = tmp / "sersir_expected"
  discard runOk(["git", "clone", "-q", core, coreExpectedDir])
  discard gitOut(coreExpectedDir, ["checkout", "-q", expectedCoreSha])

  # Publish a second commit on sersir.git (separate bad-pin branch) with IDENTICAL src/.
  let stageBadCore = tmp / "stage_bad_core"
  discard runOk(["git", "clone", "-q", coreExpectedDir, stageBadCore])
  discard gitOut(stageBadCore, ["commit", "--allow-empty", "-q", "-m",
    "S17: control commit with identical src for bad-pin check"])
  let badCoreSha = gitOut(stageBadCore, ["rev-parse", "HEAD"])
  let (_, badDiffCode) = gitTry(stageBadCore, ["diff", "--quiet", expectedCoreSha, badCoreSha, "--", "src/"])
  if badDiffCode != 0: fail("FAIL: bad-pin control commit modified src/")
  discard gitOut(stageBadCore, ["push", "-q", sersirBare, "HEAD:refs/heads/bad-pin"])
  let badJsonSha = stageAdapterRewrite(tmp, remotes, "sersir_json", json, badCoreSha, "bad-pin")

  let gitconfig = tmp / "pnak.gitconfig"
  writeFile(gitconfig, [
    "[url \"file://" & remotes & "/sersir.git\"]",
    "  insteadOf = https://github.com/gabbhack/sersir",
    "[url \"file://" & remotes & "/sersir_json.git\"]",
    "  insteadOf = https://github.com/gabbhack/sersir_json",
    "[url \"file://" & remotes & "/sersir_msgpack.git\"]",
    "  insteadOf = https://github.com/gabbhack/sersir_msgpack",
    "[url \"file://" & remotes & "/sersir_postcard.git\"]",
    "  insteadOf = https://github.com/gabbhack/sersir_postcard"
  ].join("\n") & "\n")

  # 2. Three isolated consumer projects (A42): one per adapter, NO --path.
  runIsolated(tmp, logDir, compiler, pnak, gitconfig, expectedCoreSha, "sersir_json", jsonPinSha, json, true)
  runIsolated(tmp, logDir, compiler, pnak, gitconfig, expectedCoreSha, "sersir_msgpack", mpPinSha, mp, true)
  runIsolated(tmp, logDir, compiler, pnak, gitconfig, expectedCoreSha, "sersir_postcard", pcPinSha, pc, false)

  # 3. Fourth combined consumer project (A70): ALL 3 adapters installed simultaneously, NO --path.
  let comb = tmp / "consumer_combined"
  createDir(path(comb))
  writeFile(comb / "app.nimble", [
    "requires \"https://github.com/gabbhack/sersir_json#" & jsonPinSha & "\"",
    "requires \"https://github.com/gabbhack/sersir_msgpack#" & mpPinSha & "\"",
    "requires \"https://github.com/gabbhack/sersir_postcard#" & pcPinSha & "\""
  ].join("\n") & "\n")

  let pnakEnv = envWith([("GIT_CONFIG_GLOBAL", gitconfig)])
  let (cPinOut, cPinCode) = execCmdEx(shell([pnak, "pin", "app.nimble"]), env = pnakEnv, workingDir = comb)
  let (cFetchOut, cFetchCode) =
    if cPinCode == 0: execCmdEx(shell([pnak, "fetch"]), env = pnakEnv, workingDir = comb)
    else: ("", cPinCode)
  let combPnakLog = tmp / "combined_pnak.log"
  writeFile(combPnakLog, cPinOut & cFetchOut)
  if cPinCode != 0 or cFetchCode != 0:
    fail("FAIL combined pnak:\n" & cPinOut & cFetchOut)

  # Verify SINGLE sersir core in dependency graph & deps/ directory.
  var sersirLockCount = 0
  for line in readFile(comb / "pnak.nif").splitLines():
    if "sersir\"" in line: inc sersirLockCount
  if sersirLockCount != 1:
    fail("FAIL combined: expected exactly 1 sersir entry in pnak.nif, got " & $sersirLockCount &
      "\n" & readFile(comb / "pnak.nif"))

  let combCore = gitOut(comb / "deps/sersir", ["rev-parse", "HEAD"])
  let combJson = gitOut(comb / "deps/sersir_json", ["rev-parse", "HEAD"])
  let combMp = gitOut(comb / "deps/sersir_msgpack", ["rev-parse", "HEAD"])
  let combPc = gitOut(comb / "deps/sersir_postcard", ["rev-parse", "HEAD"])
  if combCore != expectedCoreSha: fail("FAIL combined core: expected=" & expectedCoreSha & " actual=" & combCore)
  if combJson != jsonPinSha: fail("FAIL combined json: expected=" & jsonPinSha & " actual=" & combJson)
  if combMp != mpPinSha: fail("FAIL combined mp: expected=" & mpPinSha & " actual=" & combMp)
  if combPc != pcPinSha: fail("FAIL combined pc: expected=" & pcPinSha & " actual=" & combPc)
  let combDepCount = countSubdirs(comb / "deps")
  if combDepCount != 4: fail("FAIL combined: expected 4 deps, got " & $combDepCount)

  copyFile(path(core / "tests/pnak_combined.nim"), path(comb / "combined.nim"))
  var combRunLog = ""
  for mode in [@["c"], @["c", "-d:release"], @["n"], @["n", "-d:release"]]:
    var cmdArgs = @[compiler, "--silentMake"] & mode & @["-r", "combined.nim"]
    let (outStr, code) = execCmdEx(shell(cmdArgs), workingDir = comb)
    combRunLog.add outStr
    if code != 0:
      fail("FAIL combined (" & mode.join(" ") & "):\n" & combRunLog)

  let combRunLogFile = tmp / "combined_run.log"
  writeFile(combRunLogFile, combRunLog)
  saveLog(logDir, "combined.pnak.nif", comb / "pnak.nif")
  saveLog(logDir, "combined.nimony.paths", comb / "nimony.paths")
  saveLog(logDir, "combined.pnak.log", combPnakLog)
  saveLog(logDir, "combined.run.log", combRunLogFile)
  logLine("combined 4th consumer OK: single core=" & combCore & " (c/n debug+release, no --path)")

  # 4. Intentional bad-pin negative control (A42 / A107).
  let badEnv = envWith([
    ("SERSIR", coreExpectedDir),
    ("NIMONY", compiler),
    ("PNAK_GIT_CONFIG", gitconfig),
    ("PNAK_ADAPTER_SPEC", "https://github.com/gabbhack/sersir_json#" & badJsonSha)
  ])
  let (badOut, badCode) = execCmdEx(shell([json / "tests/pnak.sh"]), env = badEnv)
  let badLogFile = tmp / "badpin.log"
  writeFile(badLogFile, badOut)
  if badCode == 0:
    fail("FAIL bad-pin control: pnak.sh accepted wrong core SHA (" & badCoreSha & " != " & expectedCoreSha & ")")
  if ("expected=" & expectedCoreSha) notin badOut or ("actual=" & badCoreSha) notin badOut:
    fail("FAIL bad-pin control: missing expected/actual in output:\n" & badOut)
  saveLog(logDir, "badpin.log", badLogFile)
  logLine("bad-pin negative control OK: " & badOut.strip())

  # Also run each adapter's own tests/pnak.sh directly against the staged candidate mirror.
  for item in [("sersir_json", json, jsonPinSha), ("sersir_msgpack", mp, mpPinSha), ("sersir_postcard", pc, pcPinSha)]:
    let (name, repo, pinSha) = item
    let directEnv = envWith([
      ("SERSIR", coreExpectedDir),
      ("NIMONY", compiler),
      ("PNAK_GIT_CONFIG", gitconfig),
      ("PNAK_ADAPTER_SPEC", "https://github.com/gabbhack/" & name & "#" & pinSha)
    ])
    let (dOut, dCode) = execCmdEx(shell([repo / "tests/pnak.sh"]), env = directEnv)
    let dLogFile = tmp / (name & "_direct_pnak.log")
    writeFile(dLogFile, dOut)
    if dCode != 0:
      fail("FAIL direct tests/pnak.sh (" & name & "):\n" & dOut)
    saveLog(logDir, name & ".direct_pnak.log", dLogFile)
    logLine("adapter tests/pnak.sh OK: " & name)

  if logDir.len > 0:
    writeFile(logDir / "summary.env", [
      "MODE=" & (if not rewritePins: "real-pins" else: "rewrite-pins"),
      "CORE_HEAD_SHA=" & coreHeadSha,
      "CORE_PIN_SHA=" & expectedCoreSha,
      "BAD_CORE_SHA=" & badCoreSha,
      "JSON_SRC_SHA=" & jsonSrcSha,
      "JSON_MIRROR_SHA=" & jsonPinSha,
      "MSGPACK_SRC_SHA=" & mpSrcSha,
      "MSGPACK_MIRROR_SHA=" & mpPinSha,
      "POSTCARD_SRC_SHA=" & pcSrcSha,
      "POSTCARD_MIRROR_SHA=" & pcPinSha
    ].join("\n") & "\n")

  logLine("S17 PNAK MATRIX PASSED (A42, A70)")

try: main()
except ErrorCode as e:
  stderr.writeLine(if problem.len > 0: problem else: "pnak_matrix: " & $e)
  quit(if exitCode != 0: exitCode else: 1)
