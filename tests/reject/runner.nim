## File-based negative compile-reject runner for Sersir (S15, A40).
## Separates Sersir schema diagnostics (tests/reject/schema/) from Nimony
## compiler errors (tests/reject/nimony/) and enforces exact diagnostic matching.
import std/[algorithm, cmdline, envvars, os, osproc, strutils, syncio, tables]
from std/dirs import createDir, removeDir
from std/paths import path

type
  CaseHeader = object
    id: string
    mode: string
    category: string
    expect: string
    allowed: seq[string]

  Diagnostic = object
    schema: bool
    location, message: string

  RunResult = object
    ok: bool
    message: string

var
  problem {.threadvar.}: string
  exitCode {.threadvar.}: int

proc fail(msg: string; code = 1) {.raises, noreturn.} =
  problem = msg
  exitCode = code
  raise ErrorCode.ValueError

func shell(args: openArray[string]): string =
  result = ""
  for a in args:
    if result.len > 0: result.add ' '
    result.add quoteShellPosix(a)

proc mkTempDir(): string {.raises.} =
  let (output, code) = execCmdEx("mktemp -d")
  if code != 0: fail("FAIL: mktemp -d failed: " & output)
  result = output.strip()

proc parseHeader(file: string; hdr: var CaseHeader; err: var string): bool {.raises.} =
  let content = readFile(file)
  let lines = content.splitLines()
  if lines.len < 4:
    err = "FAIL [" & file & "]: incomplete reject metadata header"
    return false
  if lines[0].startsWith("# id: "): hdr.id = lines[0][6 .. ^1]
  else:
    err = "FAIL [" & file & "]: line 1 must be '# id: <caseId>'"
    return false
  if lines[1].startsWith("# mode: "): hdr.mode = lines[1][8 .. ^1]
  else:
    err = "FAIL [" & file & "]: line 2 must be '# mode: <check|c|n>'"
    return false
  if lines[2].startsWith("# category: "): hdr.category = lines[2][12 .. ^1]
  else:
    err = "FAIL [" & file & "]: line 3 must be '# category: <schema|nimony>'"
    return false
  if lines[3].startsWith("# expect: "): hdr.expect = lines[3][10 .. ^1].strip()
  else:
    err = "FAIL [" & file & "]: line 4 must be '# expect: <diagnostic substring>'"
    return false

  if hdr.id.len == 0 or hdr.mode.len == 0 or hdr.category.len == 0 or hdr.expect.len == 0:
    err = "FAIL [" & file & "]: incomplete reject metadata header"
    return false
  for i in 4 ..< lines.len:
    if not lines[i].startsWith("# allow: "): break
    let extra = lines[i][9 .. ^1].strip()
    if extra.len == 0:
      err = "FAIL [" & file & "]: empty allowed diagnostic"
      return false
    hdr.allowed.add extra
  let stem = splitFile(file).name
  if hdr.id != stem:
    err = "FAIL [" & file & "]: id '" & hdr.id & "' does not match filename stem '" & stem & "'"
    return false
  if hdr.mode notin ["check", "c", "n"]:
    err = "FAIL [" & file & "]: unsupported mode '" & hdr.mode & "' (expected check, c, or n)"
    return false
  if hdr.category notin ["schema", "nimony"]:
    err = "FAIL [" & file & "]: unsupported category '" & hdr.category & "' (expected schema or nimony)"
    return false
  result = true

func diagnostics(logText: string): seq[Diagnostic] =
  ## Keep overload details together with their error, excluding source paths
  ## and the compiler command. A few tests explicitly match the primary location.
  result = @[]
  var active = false
  for line in logText.splitLines():
    if line.startsWith("nifmake: ") or line.startsWith("FAILURE: ") or " Trace: " in line:
      active = false
      continue
    var text = line
    for suffix in [" (declared in ", " [in code expanded from "]:
      let at = text.find(suffix)
      if at >= 0: text.setLen(at)
    let start = text.find("Error: ")
    if start == 0 or (start > 0 and text[start - 1] == ' '):
      let msg = text[start .. ^1]
      result.add Diagnostic(schema: msg.startsWith("Error: sersir:"), location: text[0 ..< start], message: msg)
      active = true
    elif active:
      result[^1].message.add "\n" & text

proc runCase(compiler, root, cache, file: string; enforceDir: bool; quiet = false): RunResult {.raises.} =
  var hdr = default(CaseHeader)
  var err = ""
  if not parseHeader(file, hdr, err):
    return RunResult(ok: false, message: err)

  if enforceDir:
    let dirCat = extractFilename(parentDir(absolutePath(file)))
    if dirCat != hdr.category:
      return RunResult(ok: false, message: "FAIL [" & hdr.id & "]: category '" & hdr.category &
        "' does not match directory '" & dirCat & "'")

  let cmd = shell([compiler, "--silentMake", "--path:" & (root / "src"),
    "--path:" & (root / "tests"), "--nimcache:" & cache, hdr.mode, file])
  let (logText, code) = execCmdEx(cmd)
  if code == 0:
    return RunResult(ok: false, message: "FAIL [" & hdr.id & "]: unexpected compile success (expected " &
      hdr.category & " diagnostic: " & hdr.expect & ")\n" & logText)

  var found = false
  var matched = false
  var unexpected = false
  for diag in diagnostics(logText):
    if diag.schema == (hdr.category == "schema"):
      found = true
      let target = if "Error:" in hdr.expect: diag.location & diag.message else: diag.message
      if hdr.expect in target: matched = true
    else:
      var allowed = false
      for extra in hdr.allowed:
        if extra in diag.message: allowed = true
      if not allowed: unexpected = true

  let prefix = "FAIL [" & hdr.id & "]: "
  if not found:
    let wanted = if hdr.category == "schema": "sersir schema diagnostic" else: "nimony compiler error"
    return RunResult(message: prefix & "expected " & wanted & "\n" & logText)
  if not matched:
    return RunResult(message: prefix & "diagnostic mismatch (expected: " & hdr.expect & ")\n" & logText)
  if unexpected:
    return RunResult(message: prefix & "unexpected diagnostic from the other category\n" & logText)

  if not quiet:
    echo "rejected [", hdr.category, "/", hdr.mode, "] ", hdr.id
  result = RunResult(ok: true, message: "")

proc assertRunnerFails(compiler, root, cache, metaName, metaFile, wantReason: string) {.raises.} =
  let res = runCase(compiler, root, cache, metaFile, enforceDir = false, quiet = true)
  if res.ok:
    fail("A40 SELF-TEST FAILED [" & metaName & "]: runner unexpectedly passed")
  if wantReason notin res.message:
    fail("A40 SELF-TEST FAILED [" & metaName & "]: expected failure reason '" & wantReason & "'\n" & res.message)
  echo "self-test [", metaName, "] caught: ", wantReason

proc runSelfTests(compiler, root, cache, tmp: string) {.raises.} =
  let st = tmp / "selftest"
  createDir(path(st))

  # Positive control: real Sersir schema diagnostic matches exact expectation.
  let controlSchema = st / "a40ControlSchema.nim"
  writeFile(controlSchema, """# id: a40ControlSchema
# mode: check
# category: schema
# expect: sersir: skipSerializeIf is not allowed in paired schema Row.n
import sersir, named
func isZero(x: int): bool = x == 0
type Row {.serde.} = object
  n {.skipSerializeIf(isZero).}: int
var w: KeyWriter
discard encode(w, Row(n: 0))
""")
  let r1 = runCase(compiler, root, cache, controlSchema, enforceDir = false, quiet = true)
  if not r1.ok: fail(r1.message)

  # A40a: Compilation fails non-zero with real Sersir error, but expected diagnostic is wrong.
  let wrongSchema = st / "a40WrongSchemaDiag.nim"
  writeFile(wrongSchema, """# id: a40WrongSchemaDiag
# mode: check
# category: schema
# expect: sersir: intentionally wrong diagnostic
import sersir, named
func isZero(x: int): bool = x == 0
type Row {.serde.} = object
  n {.skipSerializeIf(isZero).}: int
var w: KeyWriter
discard encode(w, Row(n: 0))
""")
  assertRunnerFails(compiler, root, cache, "a40WrongSchemaDiag", wrongSchema, "diagnostic mismatch")

  # A40b: Parser error when expecting a Sersir schema diagnostic MUST fail even if substring matches.
  let parserInstead = st / "a40ParserInsteadOfSchema.nim"
  writeFile(parserInstead, """# id: a40ParserInsteadOfSchema
# mode: check
# category: schema
# expect: Error:
type Broken = object
  x: (
""")
  assertRunnerFails(compiler, root, cache, "a40ParserInsteadOfSchema", parserInstead,
    "expected sersir schema diagnostic")

  # A40c: Compilation fails non-zero with Nimony error, but expected diagnostic is wrong.
  let wrongNimony = st / "a40WrongNimonyDiag.nim"
  writeFile(wrongNimony, """# id: a40WrongNimonyDiag
# mode: check
# category: nimony
# expect: intentionally wrong nimony diagnostic
discard noSuchIdentifierAnywhere
""")
  assertRunnerFails(compiler, root, cache, "a40WrongNimonyDiag", wrongNimony, "diagnostic mismatch")

  # A40d: Valid file that compiles cleanly MUST fail the reject runner.
  let unexpectedSuccess = st / "a40UnexpectedSuccess.nim"
  writeFile(unexpectedSuccess, """# id: a40UnexpectedSuccess
# mode: check
# category: nimony
# expect: Error:
let ok = 1
discard ok
""")
  assertRunnerFails(compiler, root, cache, "a40UnexpectedSuccess", unexpectedSuccess, "unexpected compile success")

  # A40e: Sersir schema diagnostic misclassified under nimony category MUST fail.
  let schemaInNimony = st / "a40SchemaInNimonyCategory.nim"
  writeFile(schemaInNimony, """# id: a40SchemaInNimonyCategory
# mode: check
# category: nimony
# expect: sersir:
import sersir, named
func isZero(x: int): bool = x == 0
type Row {.serde.} = object
  n {.skipSerializeIf(isZero).}: int
var w: KeyWriter
discard encode(w, Row(n: 0))
""")
  assertRunnerFails(compiler, root, cache, "a40SchemaInNimonyCategory", schemaInNimony,
    "expected nimony compiler error")

  # Positive control: mode c also enforces exact schema diagnostic.
  let controlModeC = st / "a40ControlModeC.nim"
  writeFile(controlModeC, """# id: a40ControlModeC
# mode: c
# category: schema
# expect: sersir: skipSerializeIf is not allowed in paired schema Row.n
import sersir, named
func isZero(x: int): bool = x == 0
type Row {.serde.} = object
  n {.skipSerializeIf(isZero).}: int
var w: KeyWriter
discard encode(w, Row(n: 0))
""")
  let r2 = runCase(compiler, root, cache, controlModeC, enforceDir = false, quiet = true)
  if not r2.ok: fail(r2.message)

  # A40f: Unsupported compiler mode in metadata header MUST fail.
  let invalidMode = st / "a40InvalidMode.nim"
  writeFile(invalidMode, """# id: a40InvalidMode
# mode: bogus
# category: nimony
# expect: Error:
discard noSuchIdentifierAnywhere
""")
  assertRunnerFails(compiler, root, cache, "a40InvalidMode", invalidMode, "unsupported mode")

  # A40g: Substring present only in the compiler command line MUST NOT match.
  let cmdLineOnly = st / "a40CmdLineOnly.nim"
  writeFile(cmdLineOnly, """# id: a40CmdLineOnly
# mode: check
# category: nimony
# expect: --nimcache:
discard noSuchIdentifierAnywhere
""")
  assertRunnerFails(compiler, root, cache, "a40CmdLineOnly", cmdLineOnly, "diagnostic mismatch")

  # A40h: Substring present only in the test filename/path MUST NOT match.
  let filenameOnly = st / "a40FilenameOnly.nim"
  writeFile(filenameOnly, """# id: a40FilenameOnly
# mode: check
# category: nimony
# expect: a40FilenameOnly
discard noSuchIdentifierAnywhere
""")
  assertRunnerFails(compiler, root, cache, "a40FilenameOnly", filenameOnly, "diagnostic mismatch")

  let blank = st / "a40Blank.nim"
  const ControlMessage = "sersir: skipSerializeIf is not allowed in paired schema Row.n"
  let control = readFile(controlSchema)
  writeFile(blank, control.replace("a40ControlSchema", "a40Blank").replace(ControlMessage, "  "))
  assertRunnerFails(compiler, root, cache, "a40Blank", blank, "incomplete reject metadata header")

  let mixed = control & "discard unrelatedTypo\n"
  for name in ["a40MixedSchema", "a40MixedNimony", "a40ExtraError"]:
    let file = st / (name & ".nim")
    var body = mixed.replace("a40ControlSchema", name)
    if name == "a40MixedNimony":
      body = body.replace("# category: schema", "# category: nimony")
      body = body.replace(ControlMessage, "unrelatedTypo")
    elif name == "a40ExtraError":
      body = body.replace(ControlMessage, ControlMessage & "\n# allow: unrelatedTypo")
      body.add "discard anotherTypo\n"
    writeFile(file, body)
    assertRunnerFails(compiler, root, cache, name, file, "unexpected diagnostic from the other category")

  let overloadPath = st / "a40OverloadPath.nim"
  writeFile(overloadPath, """# id: a40OverloadPath
# mode: check
# category: nimony
# expect: a40OverloadPath
proc needNumber(n: int) = discard
needNumber("hello")
""")
  assertRunnerFails(compiler, root, cache, "a40OverloadPath", overloadPath, "diagnostic mismatch")

  let expanded = diagnostics("core.nim(2, 1) Error: invalid result [in code expanded from caller.nim(4, 1)]")
  if expanded.len != 1 or expanded[0].message != "Error: invalid result":
    fail("A40 SELF-TEST FAILED: source of expansion leaked into the diagnostic")

  echo "A40 reject runner self-tests passed"

proc main() {.raises.} =
  let root = if fileExists("sersir.nimble"): getCurrentDir() else: absolutePath(getEnv("SERSIR", getCurrentDir()))
  let compiler = getEnv("NIMONY", "nimony")
  var selfTestOnly = false
  var skipSelfTest = false
  var externalCache = ""
  var files: seq[string] = @[]

  let args = commandLineParams()
  var i = 0
  while i < args.len:
    let arg = args[i]
    case arg
    of "--self-test":
      selfTestOnly = true
      inc i
    of "--no-self-test":
      skipSelfTest = true
      inc i
    of "--nimcache":
      inc i
      if i >= args.len: fail("missing argument for --nimcache", 2)
      externalCache = args[i]
      inc i
    of "--help", "-h":
      echo "usage: runner [--self-test] [--no-self-test] [--nimcache DIR] [file ...]"
      return
    else:
      if arg.startsWith("-"): fail("unknown option: " & arg, 2)
      while i < args.len:
        files.add args[i]
        inc i

  let tmp = mkTempDir()
  defer:
    if dirExists(tmp): removeDir(path(tmp))

  let cache = if externalCache.len > 0: externalCache else: tmp / "cache"
  createDir(path(cache))

  if selfTestOnly:
    runSelfTests(compiler, root, cache, tmp)
    return

  if not skipSelfTest:
    runSelfTests(compiler, root, cache, tmp)

  if files.len > 0:
    for f in files:
      let res = runCase(compiler, root, cache, f, enforceDir = false)
      if not res.ok: fail(res.message)
    return

  # Verify no stray .nim files exist directly in tests/reject/ other than runner.nim.
  let rejectRoot = root / "tests/reject"
  var strays: seq[string] = @[]
  for f in walkFiles(rejectRoot / "*.nim"):
    if extractFilename(f) != "runner.nim":
      strays.add f
  if strays.len > 0:
    fail("FAIL: stray reject files outside schema/ or nimony/: " & strays.join(", "))

  var seenIds = default(Table[string, bool])
  var schemaCount = 0
  var nimonyCount = 0

  for cat in ["nimony", "schema"]:
    var catFiles: seq[string] = @[]
    for f in walkFiles(rejectRoot / cat / "*.nim"):
      catFiles.add f
    catFiles.sort()
    for f in catFiles:
      let stem = splitFile(f).name
      if seenIds.hasKey(stem):
        fail("FAIL: duplicate reject case id '" & stem & "'")
      seenIds[stem] = true
      let res = runCase(compiler, root, cache, f, enforceDir = true)
      if not res.ok: fail(res.message)
      if cat == "schema": inc schemaCount
      else: inc nimonyCount

  let total = schemaCount + nimonyCount
  if total == 0:
    fail("FAIL: no reject cases found under tests/reject/")
  echo "All ", total, " reject cases passed (", schemaCount, " schema, ", nimonyCount, " nimony)"

try: main()
except ErrorCode as e:
  stderr.writeLine(if problem.len > 0: problem else: "FAIL: " & $e)
  quit(if exitCode != 0: exitCode else: 1)
