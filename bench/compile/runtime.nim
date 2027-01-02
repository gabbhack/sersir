## Compile each executable once. Compare alternating executions, never build time.
import cases, common, host, options, reports

const
  DefaultFixtures = "core owned-keys slice-keys mp json"
  OtherFixtures = "traversal hotpaths records postcard sequences streamwrite"
  Backends = ["c", "n"]

type Fixture = object
  repo, source, name: string
  defines: Strings

func fixture(name: string): Fixture =
  result = Fixture(name: name, repo: "sersir", source: name)
  case name
  of "core": result.source = "codecs"
  of "json": result.source = "readers"
  of "owned-keys", "slice-keys":
    result.repo = "sersir_json"
    result.source = "strings"
    if name == "owned-keys": result.defines = @["-d:sersirJsonOwnedKeys"]
  of "mp", "postcard":
    result.repo = if name == "mp": "sersir_msgpack" else: "sersir_postcard"
    result.source = "records"
  of "records", "hotpaths": result.repo = "sersir_json"
  else: discard

func flags*(repo: string): Strings =
  result = @["--parallelBuild:4", "-d:release", "-d:nimTypeNames"]
  if repo == "sersir_postcard":
    result.add "--mm:../sersir/bench/counted.nim"
    result.add "--path:../sersir/bench"
  else: result.add "--mm:./bench/counted.nim"

proc prepareInputs*(root: string; names: Strings; timer: string): Fields {.raises.} =
  ## Install the study driver's timer and hash the files each fixture will compile.
  result = default(Fields)
  for name in names:
    let f = fixture(name)
    let owner = if f.repo == "sersir_postcard": "sersir" else: f.repo
    let measure = owner / "bench/measure.nim"
    if not result.hasKey(measure): writeFile(root / measure, timer)
    for path in [f.repo / "bench" / (f.source & ".nim"), measure, owner / "bench/counted.nim"]:
      if not result.hasKey(path): result[path] = digest(root / path)

proc readers*(): string {.raises.} =
  result = "import sersir, sersir_json, measure\n"
  for sample in ["wideread128", "mixed64", "choices8"]:
    var fields, checks: Strings = @[]
    var name = ""
    if sample == "choices8":
      name = "Choices"
      for i in 0 ..< 8:
        if i mod 2 == 0: fields.add "\"v" & $i & "\":" & $i
      for i in 0 ..< 8:
        fields.add "\"flag" & $i & "\":" & $(i mod 2 == 0)
        if i mod 2 == 0: checks.add "row.flag" & $i & " and row.v" & $i & " == " & $i
        else: checks.add "not row.flag" & $i
    else:
      let wide = sample == "wideread128"
      name = if wide: "Wide" else: "Mixed"
      for index in 0 ..< (if wide: 128 else: 64):
        let i = if wide: 127 - index else: index
        let key = "f" & $i
        var value = $i
        if not wide and i mod 4 == 2: value = "true"
        if not wide and i mod 4 == 3: value = "\"long-name-" & $i & "-larger-than-an-inline-string\""
        fields.add escapeJson(key) & ":" & value
        checks.add "row." & key & " == " & value
    let count = if sample == "choices8": "10000" else: "1500"
    result.add scale(sample).model.replace("Row0", name) & "proc read" & name & "(): int =\n  try:\n" &
      "    let row = fromJson(\"\"\"{" & fields.join(",") & "}\"\"\", " & name & ")\n" &
      "    if not (" & checks.join(" and ") & "): panic \"bad " & sample & "\"\n    result = 1\n" &
      "  except SerdeFailure as e: panic diagnostic(e).message\nmeasure(\"" & sample & "\", " & count & ", read" &
          name &
      ", noAlloc = " & $(sample != "mixed64") & ")\n"

proc sample*(sigs: var Signatures; line, prefix: string; allow: bool): string {.raises.} =
  let parts = line.split('\t')
  require parts.len == 4, "Invalid sample: " & line
  let timing = parts[1].split(' ')
  let allocs = parts[2].split(' ')
  require timing.len == 2 and timing[1] == "ns/op" and allocs.len == 5 and allocs[1] == "allocations" and
    allocs[2] == "/" and allocs[4] == "ops" and parts[3].startsWith("checksum="), "Invalid sample: " & line
  let values = prefix.split(',') & @[parts[0], timing[0], allocs[0], allocs[3], parts[3].substr(9)]
  var row = default(Fields)
  let cols = RuntimeCols.splitWhitespace()
  for i, key in cols: row[key] = values[i]
  discard validateOutput(sigs, row, allow)
  result = prefix & ",\"" & parts[0].replace("\"", "\"\"") & "\"," & values[5 .. ^1].join(",")

proc runtime*(cfg: Options) {.raises.} =
  let path = cfg.paths[0]
  let names = cfg.subset("fixtures", DefaultFixtures.splitWhitespace(), OtherFixtures.splitWhitespace())
  let reps = cfg.count("reps", 5)
  let allow = cfg.flag("compare-allocations")
  let prefix = taskset(cfg)
  let exe = compiler()
  var versions = cfg.versions()
  if "postcard" in names or "sequences" in names:
    for arm in ["before", "after"]:
      let key = if arm == "before": "base-postcard-ref" else: "postcard-ref"
      require cfg.flag(key), "Postcard requires --" & key
      versions[arm]["sersir_postcard"] = commit(cfg, "sersir_postcard", cfg.opt(key))
  var extra: Strings = @[]
  if cfg.flag("after-scan"):
    require cfg.opt("after-scan") in ["fast", "words"], "Choose fast or words"
    extra.add "-d:sersirJsonFastScan"
    if cfg.opt("after-scan") == "words": extra.add "-d:sersirJsonNoSimd"
  mkdir(path, true)
  var meta = metadata(exe)
  var fixtures: Strings = @[]
  var build = default(Fields)
  for name in names:
    let f = fixture(name)
    build[f.repo] = strings(flags(f.repo))
    fixtures.add arrayText([escapeJson(f.repo), escapeJson(name), escapeJson(f.source), strings(f.defines)])
  meta["flags"] = objectText(build)
  meta["extra"] = "{\"before\":[],\"after\":" & strings(extra) & "}"
  meta["versions"] = versionText(versions)
  meta["fixtures"] = arrayText(fixtures)
  meta["reps"] = $reps
  meta["cpu_model"] = meta["cpu"]
  meta["cpu"] = cfg.opt("cpu", "null")
  meta["compare_allocations"] = $allow
  let timer = readFile(here().parentDir / "measure.nim")
  for arm, pins in versions:
    let root = work() / arm
    cfg.exportSources(root, pins, true)
    let bench = root / "sersir/bench"
    if "json" in names: writeFile(bench / "readers.nim", readers())
    for name in ["traversal", "sequences", "streamwrite"]:
      if name in names: writeFile(bench / (name & ".nim"), readFile(here() / (name & ".nim")))
    let hashes = quoted(prepareInputs(root, names, timer))
    require hashes == meta.getOrDefault("inputs", hashes), "Different benchmark inputs or counters across revisions"
    meta["inputs"] = hashes
    var paths: Strings = @[]
    for repo, pin in pins: paths.add "--path:" & root / repo / "src"
    paths.add "--path:tests"
    if arm == "after": paths = paths & extra
    for backend in Backends:
      for name in names:
        echo "Build ", arm, " ", backend, " ", name
        let f = fixture(name)
        let args = @[exe, "--silentMake", backend] & flags(f.repo) & f.defines & paths &
          @["-o:" & root / (backend & "-" & name), "bench/" & f.source & ".nim"]
        discard invoke(root / f.repo, "", args)
  var expected = default(Fields)
  let csv = path / "raw.csv"
  writeFile(csv, RuntimeCols.replace(' ', ',') & "\n")
  var sigs = default(Signatures)
  var order = ["before", "after"]
  for rep in 1 .. reps:
    if rep > 1: swap(order[0], order[1])
    for backend in Backends:
      for name in names:
        for arm in order:
          let text = command(prefix & @[work() / arm / (backend & "-" & name)])
          require text.len > 0, "No samples: " & name
          var observed: Strings = @[]
          for line in linesOf(text):
            appendLine(csv, sample(sigs, line, [$rep, arm, backend, name].join(","), allow))
            observed.add line.split('\t', 1)[0]
          observed.sort()
          let manifest = strings(observed)
          require unique(observed) and expected.getOrDefault(name, manifest) == manifest,
            "Different or duplicate runtime cases: " & name & "/" & backend & "/" & arm
          expected[name] = manifest
    # Publish only once both arms and both backends agree on the case matrix.
    if rep == 1:
      meta["cases"] = objectText(expected)
      writeFile(path / "meta.json", objectText(meta) & "\n")

proc gccProbe*(cfg: Options) {.raises.} =
  let exe = compiler()
  let root = work() / "gcc"
  cfg.exportSources(root, cfg.versions()["single"])
  echo command(["gcc", "--version"]).splitLines()[0]
  for name in ["wideread128", "widewrite128"]:
    writeFile(root / "app.nim", scale(name).app & "echo \"client1\"\n")
    discard invoke(root, "", @[exe, "--silentMake", "--parallelBuild:4", "--nimcache:build", "--stdcache:" & root / "std",
      "--path:sersir/src", "--path:sersir_json/src", "c", "-o:build/program", "app.nim"])
    let sources = linesOf(command(["find", root / "build/c", "-path", "*/app*/app*.c"]))
    require sources.len == 1, "Expected one generated C unit"
    let cc = @["gcc", "-c", "-Wno-attributes", "-fwrapv", "-fno-math-errno", "-Wno-stringop-overflow", "-O1", "-I.",
        sources[0], "-o", "probe.o"]
    echo name, " ", getFileSize(sources[0]), " bytes"
    echo invoke(root, "", cc & @["-ftime-report"]).text
    var times = default(array[2, Series])
    for rep in 0 .. 2:
      for i in 0 .. 1:
        let index = (i + rep) mod 2
        let args = if index == 0: cc else: cc & @["-fno-tree-dse"]
        times[index].add float(invoke(root, "", args).ns) / 1e6
    for i, samples in times:
      var values: Strings = @[]
      for x in samples: values.add formatFloat(x, ffDecimal, 3)
      echo name, [" -O1", " -O1 -fno-tree-dse"][i], " ms: [", values.join(", "), "] median: ", median(samples)
