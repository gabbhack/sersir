## Functional checks only. No compilers, live repositories or performance assertions.
import common, evidence, host, memoryreport, metrics, options, reports, runtime, variants
import ../../src/sersir/plugin/cost

template rejects(body: untyped) {.untyped.} =
  block:
    var failed = false
    try: body
    except ErrorCode:
      failed = true
      problem = ""
    require failed, "Malformed evidence was accepted: " & astToStr(body)

func le(n, width: int): string =
  result = ""
  for i in 0 ..< width: result.add char((n shr (8 * i)) and 255)

func tag(n: int; children = 0): int = 9 or (n shl 4) or (children shl 13)
func ident(n: int): int = 8 or (n shl 5)

func envelope(body: string): string = "NIFBIN\x00\x05" & le(16 + body.len, 8) & body & "\x00"

func bif(tokens: openArray[int]; tags: Strings; pool: Strings = @[]): string =
  var body = le(tokens.len, 1) & le(tags.len, 1) & le(pool.len, 1) & repeat('\x00', 5)
  for token in tokens: body.add le(token, 4)
  for s in tags & pool: body.add le(s.len, 1) & s
  result = envelope(body)

func request(name, model: string): string =
  bif([tag(1, 1), ident(1), tag(2, 2), 11, ident(2), ident(1)], @["unusedname", "stmts"], @[model, name])

proc plugins() {.raises.} =
  let input = work() / "plugin.in.nif"
  let output = work() / "plugin.out.nif"
  for model in ["readFlagValue", "readFlag", "needtypesDemo", "deferexpansionDemo"]:
    writeFile(input, request("ssReadBody", model))
    let reply = bif([tag(3, 3), ident(1), tag(1), tag(2)], @["needtypes", "deferexpansion", "stmts"], @[model])
    writeFile(output, reply)
    let row = outputs(@[output])
    require row["read"] == 1 and row["body_bytes"] == float(reply.len), "Wrong plugin operation"
    for key in ["flag", "need", "defer"]: require row[key] == 0, "Matched a model name or nested tag"
  for op in ["optSome", "tableLookup", "tableStore", "ssCheckSlot"]:
    writeFile(input, request(op, "readFlag"))
    for i, root in ["needtypes", "deferexpansion", "stmts"]:
      writeFile(output, bif([tag(1, 1), ident(1), tag(2)], @["dependency", root], @["needtypesDemo"]))
      let row = outputs(@[output])
      for j, key in ["need", "defer", "stdops", "binding", "flag"]:
        require row[key] == float(ord(j == i)), "Wrong classification: " & key
  writeFile(output, bif([0], @[]))
  for i, op in ["keyLiteral", "ssHasMarker", "ssPlanDump", "ssWriteBody", "ssEnumWrite",
      "ssReadBodyWith", "ssEnumRead", "ssBindExpr", "ssCheckBinding", "ssCheckVia", "ssCheckViaCycle"]:
    writeFile(input, request(op, "EntryPayloadX"))
    let key = ["key_literal", "marker", "derive", "write", "write",
      "read", "read", "binding", "binding", "binding", "binding"][i]
    require outputs(@[output])[key] == 1, "Wrong column for " & op
  writeFile(input, request("optSomeOther", "tableStore"))
  rejects: discard operation(output)
  let wide = envelope("\xf9\0\0\1\1\0\0\0" & le(tag(1, 2287), 4) & le(ident(1), 4) &
    repeat('\0', 2286 * 4) & "\x05stmts\x07optSome")
  require header(wide, true) == "optSome", "Multibyte count"
  for s in ["readFlag", wide[0 .. ^3], bif([tag(1, 1)], @["stmts"]), bif([tag(1), ident(1)], @["stmts"], @[
      "tableLookup"])]:
    rejects: discard header(s, true)

proc settings() {.raises.} =
  const
    Old = """{"sersir":"old","sersir_json":"j","sersir_msgpack":"m"}"""
    New = """{"sersir":"new","sersir_json":"j2","sersir_msgpack":"m2"}"""
    Base = """{"jobs":4,"date":"now","suite":"cold","cases":["both"],"reps":3,"backends":["c"],"pins":"""
  let pair = ",\"pair\":{\"before\":" & Old & ",\"after\":" & New & "},\"run_id\":\"id\",\"arm\":"
  let before = Base & Old & pair & "\"before\"}"
  let after = Base & New & pair & "\"after\"}"
  proc verify(left, right: string) {.raises.} =
    var a = parseJson(left)
    var b = parseJson(right)
    require not a.hasError and not b.hasError, "Malformed test input"
    verifySettings(a.root, b.root)
  verify(before, after)
  verify(Base & Old & "}", Base & Old.replace("old", "new") & "}")
  verify(before.replace(New, Old), after.replace(New, Old))
  rejects: verify(after, before)
  rejects: verify(Base & Old & "}", Base & New & "}")
  for wrong in [after.replace("id\"", "other\""), after.replace(":4", ":1"), after.replace(New, Old), before]:
    rejects: verify(before, wrong)
  for key in Repos:
    let bad = before.replace("\"" & key & "\"", "\"missing\"")
    rejects: verify(bad, bad)
  let left = work() / "before"
  let right = work() / "after"
  for dir in [left, right]: mkdir(dir)
  let header = "rep,backend,case,phase,ms,need\n"
  writeFile(left / "raw.csv", header & "1,c,both,cold,10,1\n2,c,both,cold,90,0\n3,c,both,cold,20,2\n")
  writeFile(right / "raw.csv", header & "3,c,both,cold,25,2\n2,c,both,cold,80,1\n1,c,both,cold,100,1\n")
  writeFile(left / "meta.json", before)
  writeFile(right / "meta.json", after)
  let compareArgs = @[getAppFilename(), "compare", left, right]
  require command(compareArgs).endsWith("+25.0%"), "Pair builds by repetition, not CSV order"
  require command(compareArgs & @["--column", "need"]).endsWith("-"), "Undefined change for a zero baseline"
  writeFile(left / "meta.json", Base & Old & "}")
  writeFile(right / "meta.json", Base & Old.replace("old", "new") & "}")
  require command(compareArgs).endsWith("+300.0%"), "Compare independent build medians"
  rejects: discard versions(parse(@["run", "project", "path", "--base-ref", "old"]))
  rejects: discard versions(parse(@["run", "project", "path", "--paired", "--base-json-ref", "j"]))
  rejects: discard parse(@["run", "project", "path", "--cases", "both", "both"])
  let text = """--- nifmake profile ---
    nimsem   0.100s  (1 invocations)  peak 24 MiB (app.s.nif)
  concurrent RSS: 49 MiB (upper bound, 2 jobs live)
    nimsem   0.200s  (1 invocations)  peak 1.5 GiB (other.s.nif)
  concurrent RSS: 2.0 GiB (upper bound, 1 jobs live)
    nimsem   0.100s  (1 invocations)  peak 999 MiB (last.s.nif)
  concurrent RSS: 999 MiB (upper bound, 1 jobs live)
nifmake-report nimsem=3 total=3"""
  let row = profile(text)
  require row["nimsem"] == 400 and row["nimsem_mib"] == 1536 and row["rss_bound_mib"] == 2048, "RSS or timing"
  rejects: discard profile(text.replace("total=3", "total=2"))

proc measurements() {.raises.} =
  require number("0") == 0.0 and number("2.5e-2") == 0.025 and counter("123") == 123, "Decimal metrics"
  let dir = work() / "metrics"
  mkdir(dir)
  writeFile(dir / "meta.json", """{"suite":"cold","cases":["both"],"reps":1,"backends":["c"]}""")
  let cfg = parse(@["summary", dir, "--cols", "ms"])
  let header = "rep,backend,case,phase,ms,cc,cc_n,new_out,sem_bytes,cc_mib\n1,c,both,cold,"
  for bad in ["-1", "NaN", "inf", "-Inf", "1e1000", "23_", "1_2", "1e", ""]:
    writeFile(dir / "raw.csv", header & bad & ",1,1,1,2,0.5\n")
    rejects: summary(cfg)
    rejects: discard counter(bad)
  # Check every column even when the report only displays wall time.
  for bad in ["1,1,0.5,1,2,0", "1,1,1,0.5,2,0", "1,1,1,1,0.5,0", "1,1,1,1,2,-1", "1,NaN,1,1,2,0"]:
    writeFile(dir / "raw.csv", header & bad & "\n")
    rejects: summary(cfg)

proc samples() {.raises.} =
  let dir = work() / "samples"
  mkdir(dir)
  for name in ["sersir", "sersir_postcard"]: mkdir(dir / name / "bench")
  for name in ["sersir/bench/measure.nim", "sersir/bench/counted.nim", "sersir_postcard/bench/records.nim"]:
    writeFile(dir / name, "a")
  let initial = prepareInputs(dir, @["postcard"], "a")
  require initial.len == 3 and "--mm:../sersir/bench/counted.nim" in flags("sersir_postcard"), "Unexpected timers"
  writeFile(dir / "sersir/bench/measure.nim", "b")
  require quoted(initial) == quoted(prepareInputs(dir, @["postcard"], "a")), "Exported timer leaked into comparison"
  require quoted(initial) != quoted(prepareInputs(dir, @["postcard"], "b")), "Timer hash not checked"
  writeFile(dir / "sersir/bench/counted.nim", "b")
  require quoted(initial) != quoted(prepareInputs(dir, @["postcard"], "a")), "Counter hash not checked"
  writeFile(dir / "meta.json", """{"cases":{"core":["read","write"]},"fixtures":[["sersir","core","codecs",[]]],"reps":2,"compare_allocations":true}""")
  var tree = readJson(dir / "meta.json")
  var rows = @[RuntimeCols.replace(' ', ',')]
  var sigs, strict = default(Signatures)
  for version in ["before", "after"]:
    let order = if version == "before": [2, 1] else: [1, 2]
    let timings = if version == "before": ["10.75", "100"] else: ["21.50", "80"]
    for rep in order:
      for backend in ["c", "n"]:
        let prefix = [$rep, version, backend, "core"].join(",")
        let value = if version == "before": "7" else: "0"
        let line = "read\t" & timings[rep - 1] & " ns/op\t" & value & " allocations / 7 ops\tchecksum=42"
        if version == "before": discard strict.sample(line, prefix, false)
        else:
          rejects: discard strict.sample(line, prefix, false)
        rows.add sigs.sample(line, prefix, true)
        rows.add sigs.sample(line.replace("read", "write"), prefix, true)
  let path = dir / "raw.csv"
  writeFile(path, rows.join("\n"))
  compareRuntime(dir, tree.root, true)
  require "+40.0%" in command([getAppFilename(), "compare", dir]), "Median of paired runtime changes"
  var missingCases = parseJson("""{"fixtures":[["sersir","core","codecs",[]]],"reps":2,"compare_allocations":true}""")
  rejects: compareRuntime(dir, missingCases.root, true)
  for drop in [",c,core,\"read\"", ",core,\"read\""]:
    var partial: Strings = @[]
    for row in rows:
      if drop notin row: partial.add row
    writeFile(path, partial.join("\n"))
    rejects: compareRuntime(dir, tree.root, true)
  writeFile(path, rows.join("\n").replace("\"read\"", "\"other\""))
  rejects: compareRuntime(dir, tree.root, true)
  for bad in ["80,0,7,43", "80,0,6,42", "80,1,7,42", "-1,0,7,42", "NaN,0,7,42", "1e1000,0,7,42"]:
    writeFile(path, rows.join("\n").replace("2,after,n,core,\"read\",80,0,7,42", "2,after,n,core,\"read\"," & bad))
    rejects: compareRuntime(dir, tree.root, true)
  writeFile(path, rows.join("\n").replace(",0,7,42", ",0.5,7,42"))
  rejects: compareRuntime(dir, tree.root, true)
  writeFile(path, rows.join("\n").replace("2,after,n,core", "1,after,n,core"))
  rejects: compareRuntime(dir, tree.root, true)
  writeFile(path, rows[0 .. ^2].join("\n"))
  rejects: compareRuntime(dir, tree.root, true)

proc checks() {.raises.} =
  require spread(delta(@[10.0, 90.0, 20.0], @[100.0, 80.0, 25.0])) == "5 [-10, 90]", "Paired differences"
  require spread(delta(@[100.0, 80.0, 25.0], @[101.0, 90.0, 30.0])) == "5 [1, 10]", "Layout differences"
  let row = @["sample core/flat 100 800 5000 64 0", "VmHWM: 512 kB"]
  require parseSample(row, "release", "core/flat", 100)["elapsed_ns"] == "5000", "Elapsed time"
  for bad in ["100 801 5000 64 0", "50 400 5000 64 0", "100 800 5000 0 64"]:
    rejects: discard parseSample(@["sample core/flat " & bad, row[1]], "release", "core/flat", 100)
  rejects: discard parseSample(@[row[0].replace("5000", "0"), row[1]], "counted", "core/flat", 100)
  rejects: discard parseSample(@[row[0], "VmHWM: 0 kB"], "release", "core/flat", 100)

proc synthetic(dir, mode, name, text: string; build = false) {.raises.} =
  if build:
    let jobs = if name == "1-noop": "" else: "    nimsem 0.1s (1 invocations)\n"
    let counter = if mode == "counted": " \"/counter/arc.nim\"" else: ""
    writeFile(dir / (name & ".build"), "--- nifmake profile ---\n" & jobs & "nifmake-report total=0\n")
    writeFile(dir / (name & ".deps"), "\"/std/system/arc.nim\"" & counter)
    appendLine(dir / "commands", name & ".build")
  appendLine(dir / "commands", name)
  writeFile(dir / name, "build c arc " & mode & "\n" & text)

proc corrupt(root, file, find, replacement: string) {.raises.} =
  let original = readFile(root / file)
  let changed = original.replace(find, replacement)
  require original != changed, "Incomplete fixture: " & file
  writeFile(root / file, changed)
  rejects: memoryReport(root, true)
  writeFile(root / file, original)

proc offline() {.raises.} =
  let root = work() / "offline"
  mkdir(root, true)
  var meta, pins, ops, checks: Fields = default(Fields)
  for i, repo in Repos: pins[repo] = escapeJson(repeat(char(ord('a') + i), 40))
  meta["versions"] = "{\"single\":" & objectText(pins) & "}"
  meta["nimony"] = escapeJson(Revision)
  meta["phases"] = strings(Phases)
  meta["managers"] = strings(["arc"])
  meta["backends"] = strings(["c"])
  for key in ["jobs", "reps", "build_reps"]: meta[key] = "1"
  for key in ["date", "command", "system", "cpu", "compiler", "cc"]: meta[key] = escapeJson(key)
  for key in ["harness", "collectors", "binaries"]: meta[key] = "{\"x\":\"" & repeat('0', 64) & "\"}"
  var preflight = ""
  for n in [1, 8192]:
    for i in 0 .. 2:
      for j in 0 .. 2:
        preflight.add ["cleanup", $i, $j, $n, $(2 * n), $(2 * n)].join(" ") & "\n"
  for i, name in Operations:
    ops[name] = $iterations(name, 10)
    checks[name] = $Checks[i]
    preflight.add "sample " & name & " 4096 " & $(4096 * Checks[i]) & " 0 0 0\n"
  meta["checks"] = objectText(checks)
  meta["ops"] = objectText(ops)
  writeFile(root / "meta.json", objectText(meta))
  var rows = @[Columns.replace(' ', ',')]
  for mode in Modes:
    let dir = root / "logs" / ("single-c-arc-" & mode)
    mkdir(dir)
    synthetic(dir, mode, "check", preflight, true)
    if mode == "debug": continue
    let prefix = "1,single,c,arc," & mode & ","
    if mode == "counted":
      synthetic(dir, mode, "control-core-flat", "sample core/flat 4096 32768 4096 0 0\nVmHWM: 10 kB")
    else:
      synthetic(dir, mode, "seed", "1", true)
      for phase in Phases:
        let wires = if phase == "schema": "221:2\n149:2" else: "211:2\n142:2"
        let marker = if phase in ["schema", "client"]: "1" else: "0"
        synthetic(dir, mode, "1-" & phase, "1\n" & wires & "\nclient" & marker, true)
        rows.add prefix & "build/" & phase & ",,,100,,,,"
    for i, name in Operations:
      let checksum = $(iterations(name, 10) * Checks[i])
      synthetic(dir, mode, trial("1", name), "sample " & name & " " & ops[name] & " " & checksum & " 100 0 0\nVmHWM: 10 kB")
      let metrics = if mode == "release": "100,,10" else: ",100,"
      rows.add prefix & name & "," & ops[name] & "," & checksum & "," & metrics & ",0,0"
  writeFile(root / "raw.csv", rows.join("\n"))
  memoryReport(root, true)
  corrupt(root, "meta.json", "\"reps\":1", "\"reps\":0")
  corrupt(root, "meta.json", "\"jobs\":1", "\"jobs\":true")
  corrupt(root, "meta.json", "[\"arc\"]", "[\"arc\",\"arc\"]")
  corrupt(root, "meta.json", "\"core/flat\":100", "\"core/flat\":10")
  corrupt(root, "meta.json", Revision, "wrong")
  let folder = "logs/single-c-arc-counted/"
  corrupt(root, folder & "control-core-flat", "32768 4096", "32768 0")
  corrupt(root, folder & "check", "cleanup 0 0 1 2 2", "cleanup 0 0 1 0 2")
  corrupt(root, folder & "check.deps", "counter", "missing")
  corrupt(root, folder & "commands", "1-core-write", "1-core-read")
  corrupt(root, folder & "1-core-write", "100 0 0", "101 0 0")
  corrupt(root, "raw.csv", rows[^1], "")
  corrupt(root, "raw.csv", rows[^1], rows[^2])

proc processes() {.raises.} =
  # Refuse helpers in PATH so an env/timeout wrapper cannot silently return.
  let dir = work() / "child"
  mkdir(dir)
  let log = dir / "log"
  let old = getEnv("PATH")
  putEnv("PATH", dir)
  defer: putEnv("PATH", old)
  let script = """test "$XDG_CACHE_HOME" = "$PWD/xdg" && test "$PATH" = "$PWD" || exit 1
/usr/bin/head -c 262144 /dev/zero
printf tail >&2"""
  let full = invoke(dir, log, @["/bin/sh", "-c", script])
  require full.text.len == 262148 and full.text.endsWith("tail") and readFile(log) == full.text,
    "Lost stdout/stderr or final partial line"
  rejects: discard invoke(dir, log, @["/bin/sh", "-c", "printf error >&2; exit 7"])
  require readFile(log) == "error", "Missing failure log"
  var timedOut = false
  try: discard invoke(dir, log, @["/bin/sh", "-c", "printf partial; /bin/sleep 10"], 1)
  except ErrorCode:
    timedOut = "timed out" in problem
    problem = ""
  require timedOut and readFile(log) == "partial", "Missing timeout or partial output"

proc variantsCheck() {.raises.} =
  # Synthetic NIF constructor counting: distinguish Row vs Part*, strip lineinfo,
  # ignore string literals and unrelated types like FieldSlot.
  let sample = """
(stmts
  (let :s . . (str "(oconstr Row.0. (oconstr Part0.0.))"))
  (oconstr@E ViewReader.0.viei390f2)
  (oconstr Row.0.
    (kv a (oconstr Part0.0.@I,7))
    (kv b (oconstr Part1.0.@I,8)))
  (oconstr@A Row.0.~2
    (kv a (oconstr Part.0.)))
  (oconstr FieldSlot.0.Iicovdv1.~a))
"""
  let counts = countConstructors(sample)
  require counts.row == 2 and counts.parts == 3 and counts.total == 5, "Wrong NIF constructor count"
  require counts.byType.getOrDefault("FieldSlot") == 1, "Missing unrelated constructor type"
  require counts.byType.getOrDefault("Part0") == 1 and counts.byType.getOrDefault("Part1") == 1, "Missing Part breakdown"
  # Five model shapes parse, generate and match target estimator counts.
  let expected = [(1024, 0, 1024), (512, 2, 514), (256, 4, 260), (32, 10, 42), (1, 20, 21)]
  for i, label in DefaultModels:
    let spec = parseModelSpec(label)
    let gen = generateVariantModel(spec)
    require "type\n" in gen.code and "Row {.serde.} = object" in gen.code, "Missing Row in " & label
    if spec.partCount > 0:
      require "Part0 {.serde(flattenable).} = object" in gen.code, "Missing flattenable Part0 in " & label
    let est = estimateMixed(spec.rootCases, spec.partCount)
    require (est.row, est.parts, est.total) == expected[i] and not est.exceeds, "Target mismatch: " & label
  # 0+0 must generate a valid type section with Row.
  let zeroSpec = parseModelSpec("0+0")
  let zeroGen = generateVariantModel(zeroSpec)
  require "type\n  Row {.serde.} = object\n    id*: int\n" in zeroGen.code, "Invalid 0+0 generated model"
  let zeroEst = estimateMixed(0, 0)
  require (zeroEst.row, zeroEst.parts, zeroEst.total) == (1, 0, 1) and not zeroEst.exceeds, "Target mismatch: 0+0"
  # Check saturation without overflow vs linear independent children.
  let huge = estimateMixed(100, 0)
  require huge.saturated and huge.exceeds and huge.row == DefaultConstructorLimit + 1, "Missing saturation"
  let split = estimateMixed(0, 100)
  require not split.saturated and not split.exceeds and split.row == 1 and split.parts == 200 and split.total == 201,
    "Independent children must not multiply"

proc selftest*() {.raises.} =
  processes()
  settings()
  plugins()
  measurements()
  samples()
  checks()
  offline()
  variantsCheck()
  echo "Synthetic study checks passed"
