## S11 variant-cost benchmark harness (A28, A84).
## Measures Row/Part constructor counts, NIF sizes, compile time, peak RSS and
## binary size across the five mixed models from §15 (10+0, 9+1, 8+2, 5+5, 0+10).
import common, host, metrics, options, reports
import ../../src/sersir/plugin/cost
import std/osproc

const
  DefaultModels* = ["10+0", "9+1", "8+2", "5+5", "0+10"]
  VariantCols* =
    "rep backend model phase status row_ctors part_ctors total_ctors " &
    "target_row target_parts target_total body_bytes out_bytes sem_bytes bin_bytes " &
    "ms nimsem hexer arkham cc link nimsem_mib rss_bound_mib cc_mib diagnostic"

type
  ModelSpec* = object
    label*: string
    rootCases*: int
    partCount*: int
    plainParts*: bool

  CtorCounts* = object
    row*: int
    parts*: int
    total*: int
    byType*: OrderedTable[string, int]

proc parseModelSpec*(spec: string): ModelSpec {.raises.} =
  ## Parse `k+m` (k inline bool cases in Row, m flattened variant Parts)
  ## or `k+mp` (m flattened plain Parts without case, for counter verification).
  let plus = spec.find('+')
  require plus > 0 and plus < spec.len - 1, "Expected k+m model spec: " & spec
  var right = spec.substr(plus + 1)
  var plain = false
  if right.endsWith('p'):
    plain = true
    right = right[0 .. ^2]
  let k = counter(spec.substr(0, plus - 1))
  let m = counter(right)
  result = ModelSpec(label: spec, rootCases: k, partCount: m, plainParts: plain)

func generateVariantModel*(spec: ModelSpec; flattenable = false): tuple[header, code: string] =
  let header = "import std/syncio, sersir, sersir_json\n"
  var body = "type\n"
  let partPragma = if flattenable: " {.serde(flattenable).}" else: ""
  for i in 0 ..< spec.partCount:
    body.add "  Part" & $i & partPragma & " = object\n"
    if spec.plainParts:
      body.add "    pv" & $i & ": int\n"
    else:
      body.add "    case pf" & $i & ": bool\n"
      body.add "    of true: pv" & $i & ": int\n"
      body.add "    else: discard\n"
  body.add "  Row {.serde.} = object\n"
  if spec.rootCases == 0 and spec.partCount == 0:
    body.add "    id*: int\n"
  for i in 0 ..< spec.rootCases:
    body.add "    case flag" & $i & ": bool\n"
    body.add "    of true: v" & $i & ": int\n"
    body.add "    else: discard\n"
  for i in 0 ..< spec.partCount:
    body.add "    p" & $i & " {.flatten.}: Part" & $i & "\n"
  let wire = if spec.rootCases == 0 and spec.partCount == 0: "{\"id\":0}" else: "{}"
  body.add "try:\n"
  body.add "  discard fromJson(" & escapeJson(wire) & ", Row)\n"
  body.add "except SerdeFailure:\n"
  body.add "  discard\n"
  result = (header, header & body)

func isDigitWord(s: string; start: int): bool =
  if start >= s.len: return false
  for i in start ..< s.len:
    if s[i] notin {'0'..'9'}: return false
  result = true

func stripLineInfo(tok: string): string =
  ## Strip NIF line info (`@` / `~`) and symbol module suffix (`.0.mod`).
  var stop = tok.len
  for i, ch in tok:
    if ch in {'@', '~', '.'}:
      stop = i
      break
  result = tok.substr(0, stop - 1)

func isPartType*(name: string): bool =
  name == "Part" or (name.startsWith("Part") and isDigitWord(name, 4))

proc countConstructors*(nifText: string): CtorCounts =
  ## Scan semantic NIF text (`.s.nif`) for `(oconstr <TypeSym> ...)` nodes.
  ## Skips string literals and strips NIF line-info annotations.
  result = CtorCounts(byType: default(OrderedTable[string, int]))
  var i = 0
  let n = nifText.len
  while i < n:
    let ch = nifText[i]
    if ch == '"':
      inc i
      while i < n:
        if nifText[i] == '\\' and i + 1 < n: i += 2
        elif nifText[i] == '"':
          inc i
          break
        else: inc i
      continue
    if ch == '(':
      inc i
      while i < n and nifText[i] in {' ', '\t', '\r', '\n'}: inc i
      let tagStart = i
      while i < n and nifText[i] notin {' ', '\t', '\r', '\n', '(', ')', '"'}: inc i
      let rawTag = nifText.substr(tagStart, i - 1)
      let tag = stripLineInfo(rawTag)
      if tag == "oconstr":
        while i < n and nifText[i] in {' ', '\t', '\r', '\n'}: inc i
        if i < n and nifText[i] notin {'(', ')', '"'}:
          let symStart = i
          while i < n and nifText[i] notin {' ', '\t', '\r', '\n', '(', ')', '"'}: inc i
          let base = stripLineInfo(nifText.substr(symStart, i - 1))
          if base.len > 0:
            result.byType[base] = result.byType.getOrDefault(base) + 1
            if base == "Row": inc result.row
            elif isPartType(base): inc result.parts
      continue
    inc i
  result.total = result.row + result.parts

proc memos(dir: string): Fields {.raises.} =
  result = default(Fields)
  if not dirExists(dir): return
  let files = command(["find", dir, "-maxdepth", "1", "-name", "*.out.nif", "-printf", "%T@ %p\n"])
  for line in linesOf(files):
    let pair = line.split(' ', 1)
    result[pair[1]] = pair[0]

proc firstDiagnostic(text: string): string =
  for line in text.splitLines():
    let s = line.strip()
    if "sersir:" in s or "Error:" in s:
      return s.replace(",", ";").replace("\"", "'")
  for line in text.splitLines():
    let s = line.strip()
    if s.len > 0: return s.replace(",", ";").replace("\"", "'")
  result = "compile failed"

proc invokeAllowFail(dir, log: string; args: Strings; timeout = 240): tuple[text: string; ns, status: int] {.raises.} =
  ## Run compiler directly and capture non-zero status for unsupported shapes.
  try:
    let (text, ns) = invoke(dir, log, args, timeout)
    result = (text, ns, 0)
  except ErrorCode:
    let text = if log.len > 0 and fileExists(log): readFile(log) else: problem
    problem = ""
    result = (text, 0, 1)

proc targetFor(spec: ModelSpec): CostEstimate =
  if spec.plainParts:
    let root = RecordSpec(name: "Row", choices: makeBoolChoices(spec.rootCases, 2))
    let rowEst = estimateRecord(root)
    let parts = spec.partCount
    let total = satAdd(rowEst.row, parts, DefaultConstructorLimit + 1)
    CostEstimate(row: rowEst.row, parts: parts, total: total, limit: DefaultConstructorLimit,
      saturated: total > DefaultConstructorLimit, exceeds: total > DefaultConstructorLimit)
  else:
    estimateMixed(spec.rootCases, spec.partCount)

proc variants*(cfg: Options) {.raises.} =
  let outDir = cfg.paths[0]
  let modelNames = cfg.list("models", @DefaultModels)
  var specs: seq[ModelSpec] = @[]
  for name in modelNames: specs.add parseModelSpec(name)
  let backends = cfg.subset("backends", @["check", "c", "n"])
  let jobs = cfg.count("jobs", 4)
  let reps = cfg.count("reps", 3)
  let flattenable = cfg.flag("flattenable")
  let exe = compiler()
  let versions = cfg.versions()
  let pins = versions["single"]
  mkdir(outDir, true)
  mkdir(outDir / "logs")
  let dir = work() / "variants"
  cfg.exportSources(dir, pins)
  var baseArgs = @[exe, "--silentMake", "--profile", "--report", "--parallelBuild:" & $jobs,
    "--nimcache:" & dir / "build", "--stdcache:" & dir / "std"]
  for repo in Repos: baseArgs.add "--path:" & repo & "/src"

  var meta = metadata(exe)
  meta["command"] = strings(baseArgs & @["BACKEND", "-o:build/program", "app.nim"]).replace(dir, "$TMP")
  meta["pins"] = quoted(pins)
  meta["suite"] = escapeJson("variants")
  meta["models"] = strings(modelNames)
  meta["backends"] = strings(backends)
  meta["jobs"] = $jobs
  meta["reps"] = $reps
  meta["flattenable"] = $flattenable
  writeFile(outDir / "meta.json", objectText(meta) & "\n")

  # Prime stdlib + plugin build once per backend with an import-only seed.
  let header = "import std/syncio, sersir, sersir_json\n"
  var seeds = default(Table[string, string])
  for backend in backends:
    discard command(["rm", "-rf", "--", dir / "build"])
    writeFile(dir / "app.nim", header & "echo \"seed\"\n")
    let seedArgs = baseArgs & @[backend, "-o:build/program", "app.nim"]
    discard invoke(dir, outDir / "logs" / ("seed-" & backend), seedArgs, 180)
    let seedDir = dir / ("seed-" & backend)
    discard command(["mv", dir / "build", seedDir])
    seeds[backend] = seedDir

  let csv = outDir / "raw.csv"
  writeFile(csv, VariantCols.replace(' ', ',') & "\n")

  var rows: seq[Fields] = @[]
  for rep in 1 .. reps:
    for backend in backends:
      for spec in specs:
        let target = targetFor(spec)
        let generated = generateVariantModel(spec, flattenable)
        for phase in ["cold", "warm"]:
          let logName = [$rep, backend, spec.label, phase].join("-")
          if phase == "cold":
            discard command(["rm", "-rf", "--", dir / "build"])
            discard command(["cp", "-a", seeds[backend], dir / "build"])
            writeFile(dir / "app.nim", generated.code & "echo \"cold" & $rep & "\"\n")
          else:
            writeFile(dir / "app.nim", generated.code & "echo \"warm" & $rep & "\"\n")
          let buildDir = dir / "build"
          let before = memos(buildDir)
          let args = baseArgs & @[backend, "-o:build/program", "app.nim"]
          let res = invokeAllowFail(dir, outDir / "logs" / logName, args, 240)
          var row = default(Fields)
          row["rep"] = $rep
          row["backend"] = backend
          row["model"] = spec.label
          row["phase"] = phase
          row["target_row"] = $target.row
          row["target_parts"] = $target.parts
          row["target_total"] = $target.total
          if res.status != 0:
            let diag = firstDiagnostic(res.text)
            if "sersir:" notin res.text:
              fail(logName & ": unexpected compiler failure: " & diag)
            row["status"] = "rejected"
            for col in ["row_ctors", "part_ctors", "total_ctors", "body_bytes", "out_bytes", "sem_bytes",
                        "bin_bytes", "ms", "nimsem", "hexer", "arkham", "cc", "link",
                        "nimsem_mib", "rss_bound_mib", "cc_mib"]:
              row[col] = "0"
            row["diagnostic"] = diag
            var vals: Strings = @[]
            for col in VariantCols.splitWhitespace(): vals.add row[col]
            appendLine(csv, vals.join(","))
            rows.add row
            echo logName, " rejected: ", row["diagnostic"]
            if phase == "cold": break # Skip warm phase if cold failed
          else:
            if backend != "check":
              let expected = (if phase == "cold": "cold" else: "warm") & $rep
              let actual = linesOf(invoke(dir, "", @[buildDir / "program"], 10).text)
              require actual == @[expected], logName & ": unexpected output"
            var changes: Strings = @[]
            for file, stamp in memos(buildDir):
              if before.getOrDefault(file) != stamp: changes.add file
            let prof = profile(res.text)
            let outs = outputs(changes)
            var semPath = ""
            for file in walkFiles(buildDir / "app*.s.nif"):
              semPath = file
              break
            require semPath.len > 0, logName & ": missing app*.s.nif"
            let semBytes = getFileSize(semPath)
            let ctors = countConstructors(readFile(semPath))
            let binBytes =
              if backend != "check" and fileExists(buildDir / "program"): getFileSize(buildDir / "program")
              else: 0
            row["status"] = "ok"
            row["row_ctors"] = $ctors.row
            row["part_ctors"] = $ctors.parts
            row["total_ctors"] = $ctors.total
            row["body_bytes"] = $int(outs["body_bytes"])
            row["out_bytes"] = $int(outs["out_bytes"])
            row["sem_bytes"] = $semBytes
            row["bin_bytes"] = $binBytes
            row["ms"] = formatFloat(float((res.ns + 500) div 1000) / 1000.0, ffDecimal, 3)
            for col in ["nimsem", "hexer", "arkham", "cc", "link"]:
              row[col] = $int(prof[col])
            for col in ["nimsem_mib", "rss_bound_mib", "cc_mib"]:
              row[col] = formatFloat(prof[col], ffDecimal, 1)
            row["diagnostic"] = ""
            var vals: Strings = @[]
            for col in VariantCols.splitWhitespace(): vals.add row[col]
            appendLine(csv, vals.join(","))
            rows.add row
            echo logName, " ok row=", ctors.row, " part=", ctors.parts, " body=", int(outs["body_bytes"]),
              "B sem=", semBytes, "B ms=", row["ms"]

  # Write checksums of evidence files outside git.
  var sumLines: Strings = @[]
  for f in [outDir / "meta.json", outDir / "raw.csv"]:
    sumLines.add digest(f) & "  " & f.extractFilename
  var logFiles: Strings = @[]
  for f in walkFiles(outDir / "logs" / "*"): logFiles.add f
  logFiles.sort()
  for f in logFiles:
    sumLines.add digest(f) & "  logs/" & f.extractFilename
  writeFile(outDir / "checksums.sha256", sumLines.join("\n") & "\n")
