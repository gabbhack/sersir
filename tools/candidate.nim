## Verify a coordinated Sersir release across the core and its three adapters.
## Strictly separates exact candidate verification from 4-main observation and
## `latest` compiler checks. Never mutates repository manifests.
import std/[cmdline, envvars, os, osproc, strutils, syncio, tables]
import releasepins
from std/dirs import createDir, removeDir, walkDir
from std/paths import path, `$`

const
  Usage = """usage:
  candidate record <manifest> <sersir> <json> <msgpack> <postcard> [--core-sha SHA]
  candidate observe-main <manifest> <sersir> <json> <msgpack> <postcard>
  candidate check <manifest> <sersir> <json> <msgpack> <postcard> [--check-manifests] [--check-core-ci]
  candidate selftest [sersir] <json> <msgpack> <postcard>"""

func shell(args: openArray[string]): string =
  result = ""
  for a in args:
    if result.len > 0: result.add ' '
    result.add quoteShellPosix(a)

var
  problem {.threadvar.}: string
  exitCode {.threadvar.}: int

proc fail(msg: string; code = 1) {.raises, noreturn.} =
  problem = msg
  exitCode = code
  raise ErrorCode.ValueError

proc usage() {.raises, noreturn.} =
  fail(Usage, 2)

proc mkTempDir(): string {.raises.} =
  let (output, code) = execCmdEx("mktemp -d")
  if code != 0: fail("candidate: mktemp -d failed: " & output)
  result = output.strip()

proc gitOut(repo: string; args: openArray[string]): string {.raises.} =
  var full = @["git", "-C", repo]
  for a in args: full.add a
  let (output, code) = execCmdEx(shell(full))
  if code != 0: fail("candidate: git failed (" & full.join(" ") & "): " & output.strip())
  result = output.strip()

proc gitTry(repo: string; args: openArray[string]): (string, int) {.raises.} =
  var full = @["git", "-C", repo]
  for a in args: full.add a
  result = execCmdEx(shell(full))

proc pinnedNimonySha(core: string): string {.raises.} =
  let text = readFile(core / "tools/nimony.sh")
  for line in text.splitLines():
    let s = line.strip()
    if s.startsWith("pinned) revision="):
      let tail = s["pinned) revision=".len .. ^1]
      let parts = tail.splitWhitespace()
      if parts.len > 0 and isSha(parts[0]): return parts[0]
  result = ""

proc protocolVersionOf(core: string): string {.raises.} =
  let text = readFile(core / "src/sersir/protocol.nim")
  for line in text.splitLines():
    let s = line.strip()
    if s.startsWith("SersirProtocolVersion* = "):
      var tail = s["SersirProtocolVersion* = ".len .. ^1].strip()
      var digits = ""
      for c in tail:
        if c in {'0'..'9'}: digits.add c
        else: break
      if digits.len > 0: return digits
  result = ""

proc adapterProtocolOf(repo: string; err: var string): string {.raises.} =
  var boundary = ""
  for kind, p in walkDir(path(repo / "src")):
    if kind == pcDir:
      let candidate = $p / "boundary.nim"
      if fileExists(candidate):
        boundary = candidate
        break
  if boundary.len == 0:
    err = "missing boundary.nim in " & repo
    return ""
  let text = readFile(boundary)
  const Needle = "when SersirProtocolVersion != "
  for line in text.splitLines():
    let guard = line.strip()
    if guard.startsWith(Needle):
      var digits = ""
      for i in Needle.len ..< guard.len:
        if guard[i] in {'0'..'9'}: digits.add guard[i]
        else: break
      if digits.len > 0: return digits
  err = "missing SersirProtocolVersion check in " & boundary
  result = ""

proc requireCleanRepo(name, repo: string; err: var string): bool {.raises.} =
  let dirty = gitOut(repo, ["status", "--porcelain"])
  if dirty.len > 0:
    err = "candidate: dirty working tree in " & name & " (" & repo & "):\n" & dirty
    return false
  result = true

proc checkShaMatch(label, expected, actual: string; err: var string): bool =
  if actual != expected:
    err = "candidate: SHA mismatch for " & label & ": expected=" & expected & " actual=" & actual
    return false
  result = true

proc writeManifest(mode, outPath, core, json, mp, pc: string; explicitCoreSha: string;
    err: var string): bool {.raises.} =
  let cSha = gitOut(core, ["rev-parse", "HEAD"])
  let jSha = gitOut(json, ["rev-parse", "HEAD"])
  let mSha = gitOut(mp, ["rev-parse", "HEAD"])
  let pSha = gitOut(pc, ["rev-parse", "HEAD"])
  let nimSha = pinnedNimonySha(core)
  let proto = protocolVersionOf(core)

  var corePinSha = explicitCoreSha
  if corePinSha.len == 0:
    corePinSha = cSha
    # The CI-only pin bump is HEAD on the release branch or the second parent after merge.
    for rev in ["HEAD^", "HEAD^2^"]:
      let (parentOut, pCode) = gitTry(core, ["rev-parse", "--verify", rev])
      if pCode != 0: continue
      let parent = parentOut.strip()
      let changed = gitOut(core, ["diff", "--name-only", parent, cSha])
      if changed == ".github/workflows/ci.yml":
        let jPin = extractNimbleCoreSha(json / "sersir_json.nimble")
        let mPin = extractNimbleCoreSha(mp / "sersir_msgpack.nimble")
        let pPin = extractNimbleCoreSha(pc / "sersir_postcard.nimble")
        if jPin == parent and mPin == parent and pPin == parent:
          corePinSha = parent
          break

  if mode == "candidate":
    if not requireCleanRepo("sersir", core, err): return false
    if not requireCleanRepo("sersir_json", json, err): return false
    if not requireCleanRepo("sersir_msgpack", mp, err): return false
    if not requireCleanRepo("sersir_postcard", pc, err): return false

  let outDir = parentDir(outPath)
  if outDir.len > 0: createDir(path(outDir))

  proc originOf(repo: string): string {.raises.} =
    let (o, code) = gitTry(repo, ["remote", "get-url", "origin"])
    if code == 0 and o.strip().len > 0: o.strip() else: "local"

  let body = [
    "MODE=" & mode,
    "PROTOCOL_VERSION=" & proto,
    "NIMONY_TRACK=pinned",
    "NIMONY_SHA=" & nimSha,
    "SERSIR_SHA=" & cSha,
    "SERSIR_CORE_SHA=" & corePinSha,
    "SERSIR_JSON_SHA=" & jSha,
    "SERSIR_MSGPACK_SHA=" & mSha,
    "SERSIR_POSTCARD_SHA=" & pSha,
    "SERSIR_BRANCH=" & gitOut(core, ["rev-parse", "--abbrev-ref", "HEAD"]),
    "SERSIR_JSON_BRANCH=" & gitOut(json, ["rev-parse", "--abbrev-ref", "HEAD"]),
    "SERSIR_MSGPACK_BRANCH=" & gitOut(mp, ["rev-parse", "--abbrev-ref", "HEAD"]),
    "SERSIR_POSTCARD_BRANCH=" & gitOut(pc, ["rev-parse", "--abbrev-ref", "HEAD"]),
    "SERSIR_ORIGIN=" & originOf(core),
    "SERSIR_JSON_ORIGIN=" & originOf(json),
    "SERSIR_MSGPACK_ORIGIN=" & originOf(mp),
    "SERSIR_POSTCARD_ORIGIN=" & originOf(pc)
  ].join("\n") & "\n"
  writeFile(outPath, body)
  result = true

proc parseManifest(path: string): Table[string, string] {.raises.} =
  result = default(Table[string, string])
  for line in readFile(path).splitLines():
    let s = line.strip()
    if s.len == 0 or s.startsWith("#"): continue
    let eq = s.find('=')
    if eq > 0:
      result[s[0 ..< eq]] = s[eq + 1 .. ^1]

proc checkManifest(manifest, core, json, mp, pc: string; checkManifests, checkCoreCi: bool;
    trackOverride: string; err: var string; quiet = false): bool {.raises.} =
  if not fileExists(manifest):
    err = "candidate: manifest not found: " & manifest
    return false
  let env = parseManifest(manifest)
  let mode = env.getOrDefault("MODE")
  let protoVer = env.getOrDefault("PROTOCOL_VERSION")
  let nimTrack = env.getOrDefault("NIMONY_TRACK")
  let nimSha = env.getOrDefault("NIMONY_SHA")
  let sersirSha = env.getOrDefault("SERSIR_SHA")
  let sersirCoreSha = env.getOrDefault("SERSIR_CORE_SHA")
  let jsonSha = env.getOrDefault("SERSIR_JSON_SHA")
  let mpSha = env.getOrDefault("SERSIR_MSGPACK_SHA")
  let pcSha = env.getOrDefault("SERSIR_POSTCARD_SHA")

  if mode != "candidate":
    err = "candidate: refusing non-candidate manifest (expected=candidate actual=" & mode &
      "); 4-main observation is not a release check"
    return false
  let effTrack = if trackOverride.len > 0: trackOverride else: nimTrack
  if effTrack != "pinned":
    err = "candidate: refusing compiler track '" & effTrack & "' (expected=pinned actual=" & effTrack &
      "); latest compiler is observation only"
    return false

  let actualNim = pinnedNimonySha(core)
  if not isSha(actualNim):
    err = "candidate: invalid compiler pin in tools/nimony.sh"
    return false
  if not checkShaMatch("nimony(tools/nimony.sh)", nimSha, actualNim, err): return false

  let actualProto = protocolVersionOf(core)
  if actualProto != protoVer or actualProto != "4":
    err = "candidate: protocol mismatch in sersir: expected=" & protoVer & " actual=" & actualProto
    return false

  for pair in [("sersir_json", json), ("sersir_msgpack", mp), ("sersir_postcard", pc)]:
    let (name, repo) = pair
    let ap = adapterProtocolOf(repo, err)
    if ap.len == 0: return false
    if ap != protoVer:
      err = "candidate: protocol mismatch in " & name & ": expected=" & protoVer & " actual=" & ap
      return false

  if not requireCleanRepo("sersir", core, err): return false
  if not requireCleanRepo("sersir_json", json, err): return false
  if not requireCleanRepo("sersir_msgpack", mp, err): return false
  if not requireCleanRepo("sersir_postcard", pc, err): return false

  if not checkShaMatch("sersir", sersirSha, gitOut(core, ["rev-parse", "HEAD"]), err): return false
  if not checkShaMatch("sersir_json", jsonSha, gitOut(json, ["rev-parse", "HEAD"]), err): return false
  if not checkShaMatch("sersir_msgpack", mpSha, gitOut(mp, ["rev-parse", "HEAD"]), err): return false
  if not checkShaMatch("sersir_postcard", pcSha, gitOut(pc, ["rev-parse", "HEAD"]), err): return false

  # Acyclic release pin verification:
  # - Stage A (--check-manifests): all 3 adapters (*.nimble & ci.yml) pin expected core SHA.
  # - Stage B (--check-core-ci): sersir/.github/workflows/ci.yml pins the 3 adapter SHAs.
  let expectedCorePin = if sersirCoreSha.len > 0: sersirCoreSha else: sersirSha
  if checkManifests or checkCoreCi:
    if not isSha(expectedCorePin):
      err = "candidate: invalid core pin: " & expectedCorePin
      return false
    if expectedCorePin != sersirSha:
      let (_, ancCode) = gitTry(core, ["merge-base", "--is-ancestor", expectedCorePin, sersirSha])
      if ancCode != 0:
        err = "candidate: SERSIR_CORE_SHA is not an ancestor of SERSIR_SHA: expected=" &
          expectedCorePin & " actual=" & sersirSha
        return false
      let changedFiles = gitOut(core, ["diff", "--name-only", expectedCorePin, sersirSha])
      if changedFiles != ".github/workflows/ci.yml":
        err = "candidate: core CI bump changed non-CI files (" & changedFiles & ") between " &
          expectedCorePin & " and " & sersirSha
        return false
      let (before, code) = gitTry(core, ["show", expectedCorePin & ":.github/workflows/ci.yml"])
      if code != 0 or not onlyAdapterPinsChanged(before, readFile(core / ".github/workflows/ci.yml")):
        err = "candidate: only adapter refs may change in the core CI bump"
        return false
  if checkManifests:
    for pair in [("sersir_json", json), ("sersir_msgpack", mp), ("sersir_postcard", pc)]:
      let (name, repo) = pair
      if not checkShaMatch(name & "/ci.yml->sersir", expectedCorePin,
          extractWorkflowRef(repo / ".github/workflows/ci.yml", "gabbhack/sersir"), err):
        return false
      if not checkShaMatch(name & "/" & name & ".nimble->sersir", expectedCorePin,
          extractNimbleCoreSha(repo / (name & ".nimble")), err):
        return false

  if checkCoreCi:
    let coreCi = core / ".github/workflows/ci.yml"
    if not checkShaMatch("sersir/ci.yml->sersir_json", jsonSha,
        extractWorkflowRef(coreCi, "gabbhack/sersir_json"), err): return false
    if not checkShaMatch("sersir/ci.yml->sersir_msgpack", mpSha,
        extractWorkflowRef(coreCi, "gabbhack/sersir_msgpack"), err): return false
    if not checkShaMatch("sersir/ci.yml->sersir_postcard", pcSha,
        extractWorkflowRef(coreCi, "gabbhack/sersir_postcard"), err): return false

  if not quiet:
    echo "candidate OK: protocol=", protoVer, " nimony=", nimSha, " sersir=", sersirSha,
      " json=", jsonSha, " msgpack=", mpSha, " postcard=", pcSha
  result = true

proc cmdSelftest(core, json, mp, pc: string) {.raises.} =
  let tmp = mkTempDir()
  defer:
    if dirExists(tmp): removeDir(path(tmp))

  var err = ""
  # Recording candidates and main branch observations must leave the repositories untouched.
  if not writeManifest("candidate", tmp / "candidate.env", core, json, mp, pc, "", err): fail(err)
  if not writeManifest("observe-main", tmp / "observe.env", core, json, mp, pc, "", err): fail(err)
  if not checkManifest(tmp / "candidate.env", core, json, mp, pc, false, false, "", err): fail(err)

  # Separation: observe-main must be rejected as a release candidate.
  if checkManifest(tmp / "observe.env", core, json, mp, pc, false, false, "", err, quiet = true):
    fail("selftest FAIL: observe-main was accepted as a release candidate")
  if "expected=candidate actual=observe-main" notin err:
    fail("selftest FAIL: unexpected observe-main error: " & err)

  # Separation: latest compiler track must be rejected as a release verification.
  if checkManifest(tmp / "candidate.env", core, json, mp, pc, false, false, "latest", err, quiet = true):
    fail("selftest FAIL: latest compiler track was accepted")
  if "expected=pinned actual=latest" notin err:
    fail("selftest FAIL: unexpected latest-track error: " & err)

  # A different commit with identical source files must still fail the pin check.
  let jsonSameSrc = tmp / "json_same_src"
  discard execCmdEx(shell(["git", "clone", "-q", json, jsonSameSrc]))
  discard gitOut(jsonSameSrc, ["commit", "--allow-empty", "-q", "-m", "Create a commit with identical source files"])
  let origJson = gitOut(json, ["rev-parse", "HEAD"])
  let altJson = gitOut(jsonSameSrc, ["rev-parse", "HEAD"])
  if origJson == altJson: fail("selftest FAIL: synthetic commit matched original SHA")
  let (_, diffCode) = gitTry(jsonSameSrc, ["diff", "--quiet", origJson, altJson, "--", "src/"])
  if diffCode != 0: fail("selftest FAIL: synthetic commit modified src/")

  if checkManifest(tmp / "candidate.env", core, jsonSameSrc, mp, pc, false, false, "", err, quiet = true):
    fail("selftest FAIL: substituted same-src commit was accepted")
  if ("expected=" & origJson & " actual=" & altJson) notin err:
    fail("selftest FAIL: unexpected same-src error: " & err)
  echo "selftest (same-src different-commit repo) blocked: ", err

  # Stage A (positive): all 3 adapters pin frozen core SHA -> --check-manifests MUST PASS.
  let mCore = tmp / "m_core"
  let mJson = tmp / "m_json"
  let mMp = tmp / "m_mp"
  let mPc = tmp / "m_pc"
  for pair in [(core, mCore), (json, mJson), (mp, mMp), (pc, mPc)]:
    let (outStr, code) = execCmdEx(shell(["git", "clone", "-q", pair[0], pair[1]]))
    if code != 0: fail("selftest clone failed: " & outStr)

  let boundary = mJson / "src/sersir_json/boundary.nim"
  let guard = readFile(boundary)
  writeFile(boundary, "# when SersirProtocolVersion != 0:\n" & guard)
  if adapterProtocolOf(mJson, err) != protocolVersionOf(mCore):
    fail("selftest FAIL: a commented guard hid the active protocol check")
  writeFile(boundary, guard)

  let mcSha = gitOut(mCore, ["rev-parse", "HEAD"])
  let fixture = tmp / "test.nimble"
  const Req = "requires \"https://github.com/gabbhack/sersir#"
  let pinned = Req & mcSha & "\"\n"
  writeFile(fixture, "# " & pinned & Req & "main\"\n")
  if extractNimbleCoreSha(fixture) != "" or not replaceNimblePin(fixture, mcSha) or
      readFile(fixture) != "# " & pinned & pinned:
    fail("selftest FAIL: expected to rewrite only the active #main dependency")
  writeFile(fixture, pinned & pinned)
  if extractNimbleCoreSha(fixture) != "": fail("selftest FAIL: duplicate dependency accepted")
  writeFile(fixture, Req & mcSha & "a\"\n")
  if extractNimbleCoreSha(fixture) != "": fail("selftest FAIL: overlong dependency pin accepted")
  writeFile(fixture, "repository: gabbhack/sersir\nref: " & mcSha & "a\n")
  if extractWorkflowRef(fixture, "gabbhack/sersir") != "": fail("selftest FAIL: overlong workflow ref accepted")
  for pair in [(mJson, "sersir_json"), (mMp, "sersir_msgpack"), (mPc, "sersir_postcard")]:
    let (dir, pkg) = pair
    if not replaceNimblePin(dir / (pkg & ".nimble"), mcSha): fail("selftest: cannot pin " & pkg)
    replaceWorkflowRef(dir / ".github/workflows/ci.yml", "gabbhack/sersir", mcSha)
    discard gitOut(dir, ["add", pkg & ".nimble", ".github/workflows/ci.yml"])
    discard gitOut(dir, ["commit", "--allow-empty", "-q", "-m", "Update core pins for release verification"])

  if not writeManifest("candidate", tmp / "stageA.env", mCore, mJson, mMp, mPc, "", err): fail(err)
  if not checkManifest(tmp / "stageA.env", mCore, mJson, mMp, mPc, true, false, "", err): fail(err)
  echo "selftest (Stage A aligned adapter manifests) PASSED"

  # Stage A (negative): drift one adapter's .nimble to a different core SHA -> MUST FAIL.
  let mJsonDrift = tmp / "m_json_drift"
  discard execCmdEx(shell(["git", "clone", "-q", mJson, mJsonDrift]))
  const FakeCoreSha = "1111111111111111111111111111111111111111"
  if not replaceNimblePin(mJsonDrift / "sersir_json.nimble", FakeCoreSha): fail("selftest: cannot drift JSON")
  discard gitOut(mJsonDrift, ["add", "sersir_json.nimble"])
  discard gitOut(mJsonDrift, ["commit", "-q", "-m", "Drift nimble core pin for release verification"])
  if not writeManifest("candidate", tmp / "stageA_drift.env", mCore, mJsonDrift, mMp, mPc, "", err): fail(err)
  if checkManifest(tmp / "stageA_drift.env", mCore, mJsonDrift, mMp, mPc, true, false, "", err, quiet = true):
    fail("selftest FAIL: drifted nimble pin was accepted")
  if ("expected=" & mcSha & " actual=" & FakeCoreSha) notin err:
    fail("selftest FAIL: unexpected nimble drift error: " & err)
  echo "selftest (drifted nimble pin) blocked: ", err

  # Stage B (positive): CI-only bump commit on sersir pinning the 3 adapter SHAs ->
  # writeManifest detects SERSIR_CORE_SHA automatically without manual edits!
  let mjSha = gitOut(mJson, ["rev-parse", "HEAD"])
  let mmSha = gitOut(mMp, ["rev-parse", "HEAD"])
  let mpSha = gitOut(mPc, ["rev-parse", "HEAD"])
  let coreCi = mCore / ".github/workflows/ci.yml"
  let before = readFile(coreCi)
  replaceWorkflowRef(coreCi, "gabbhack/sersir_json", mjSha)
  replaceWorkflowRef(coreCi, "gabbhack/sersir_msgpack", mmSha)
  replaceWorkflowRef(coreCi, "gabbhack/sersir_postcard", mpSha)
  if onlyAdapterPinsChanged(before, readFile(coreCi) & "# another change\n"):
    fail("selftest FAIL: accepted unrelated workflow edits in the pin bump")
  discard gitOut(mCore, ["add", ".github/workflows/ci.yml"])
  discard gitOut(mCore, ["commit", "-q", "-m", "Update adapter pins in ci.yml for release verification"])
  if not writeManifest("candidate", tmp / "stageB.env", mCore, mJson, mMp, mPc, "", err): fail(err)
  if ("SERSIR_CORE_SHA=" & mcSha) notin readFile(tmp / "stageB.env"):
    fail("selftest FAIL: Stage B manifest missing auto-detected SERSIR_CORE_SHA=" & mcSha)
  if not checkManifest(tmp / "stageB.env", mCore, mJson, mMp, mPc, true, true, "", err): fail(err)
  echo "selftest (Stage B CI-only bump + adapter manifests) PASSED"

  # GitHub keeps the previous main tip as first parent, not the pinned core.
  let release = gitOut(mCore, ["rev-parse", "HEAD"])
  discard gitOut(mCore, ["checkout", "--detach", "-q", mcSha])
  discard gitOut(mCore, ["commit", "--allow-empty", "-q", "-m", "Advance main"])
  discard gitOut(mCore, ["merge", "--no-ff", "--no-edit", "-q", release])
  if not writeManifest("candidate", tmp / "merge.env", mCore, mJson, mMp, mPc, "", err): fail(err)
  if not checkManifest(tmp / "merge.env", mCore, mJson, mMp, mPc, true, true, "", err): fail(err)
  echo "selftest (merged Stage B + adapter manifests) PASSED"

  # Stage B (negative): add an empty same-src commit to m_json so sersir/ci.yml drifts -> MUST FAIL.
  discard gitOut(mJson, ["commit", "--allow-empty", "-q", "-m", "Synthetic adapter commit with identical src"])
  let newMj = gitOut(mJson, ["rev-parse", "HEAD"])
  if not writeManifest("candidate", tmp / "stageB_drift.env", mCore, mJson, mMp, mPc, "", err): fail(err)
  if ("SERSIR_CORE_SHA=" & mcSha) notin readFile(tmp / "stageB_drift.env"):
    fail("selftest FAIL: Stage B drift manifest missing auto-detected SERSIR_CORE_SHA=" & mcSha)
  if checkManifest(tmp / "stageB_drift.env", mCore, mJson, mMp, mPc, false, true, "", err, quiet = true):
    fail("selftest FAIL: drifted sersir/ci.yml pin was accepted")
  if ("expected=" & newMj & " actual=" & mjSha) notin err:
    fail("selftest FAIL: unexpected Stage B drift error: " & err)
  echo "selftest (drifted sersir/ci.yml pin) blocked: ", err

  # Verify original 4 repos had zero mutations throughout the self-test.
  if not requireCleanRepo("sersir", core, err): fail(err)
  if not requireCleanRepo("sersir_json", json, err): fail(err)
  if not requireCleanRepo("sersir_msgpack", mp, err): fail(err)
  if not requireCleanRepo("sersir_postcard", pc, err): fail(err)
  echo "Candidate self-test passed"

proc main() {.raises.} =
  let args = commandLineParams()
  if args.len == 0: usage()
  var err = ""
  case args[0]
  of "record":
    if args.len == 6:
      if not writeManifest("candidate", args[1], args[2], args[3], args[4], args[5], "", err): fail(err)
    elif args.len == 8 and args[6] == "--core-sha":
      if not writeManifest("candidate", args[1], args[2], args[3], args[4], args[5], args[7], err): fail(err)
    else: usage()
  of "observe-main":
    if args.len != 6: usage()
    if not writeManifest("observe-main", args[1], args[2], args[3], args[4], args[5], "", err): fail(err)
  of "check":
    if args.len < 6 or args.len > 8: usage()
    var checkManifests = false
    var checkCoreCi = false
    for i in 6 ..< args.len:
      case args[i]
      of "--check-manifests": checkManifests = true
      of "--check-core-ci": checkCoreCi = true
      else: fail("candidate: unknown option: " & args[i], 2)
    let override = getEnv("NIMONY_TRACK_OVERRIDE", "")
    if not checkManifest(args[1], args[2], args[3], args[4], args[5], checkManifests, checkCoreCi, override, err):
      fail(err)
  of "selftest":
    if args.len == 4:
      cmdSelftest(getEnv("SERSIR", "."), args[1], args[2], args[3])
    elif args.len == 5:
      cmdSelftest(args[1], args[2], args[3], args[4])
    else: usage()
  else: usage()

try: main()
except ErrorCode as e:
  stderr.writeLine(if problem.len > 0: problem else: "candidate: " & $e)
  quit(if exitCode != 0: exitCode else: 1)
