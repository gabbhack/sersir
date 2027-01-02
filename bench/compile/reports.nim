## Validate sample identity and completeness before calculating any statistics.
import common, compilebench, metrics, options, std/parsecsv

type
  Series* = seq[float]
  Groups = OrderedTable[string, seq[Fields]]
  Signatures* = object
    checks, allocations: Fields

proc readRows*(path: string; expected = ""): seq[Fields] {.raises.} =
  result = @[]
  require fileExists(path / "raw.csv"), "No measurements: " & path
  var csv = default(CsvParser)
  csv.open(path / "raw.csv")
  defer: csv.close()
  csv.readHeaderRow()
  require csv.headers.len > 0 and unique(csv.headers), "Invalid CSV header"
  if expected.len > 0: require csv.headers == expected.splitWhitespace(), "Unexpected CSV header"
  while csv.readRow(csv.headers.len):
    var row = default(Fields)
    for i, col in csv.headers: row[col] = csv.row[i]
    result.add row

proc median*(values: Series): float {.raises.} =
  require values.len > 0, "Empty sample"
  var xs = values
  xs.sort()
  let lower = xs[(xs.len - 1) div 2]
  result = lower + (xs[xs.len div 2] - lower) / 2.0

proc deviation(xs: Series; center: float): float {.raises.} =
  var diffs: Series = @[]
  for x in xs: diffs.add abs(x - center)
  result = median(diffs)

proc change(before, after: Series): string {.raises.} =
  require before.len == after.len, "Unpaired samples"
  var ratios: Series = @[]
  for i, baseline in before:
    if baseline == 0.0: return "-"
    ratios.add after[i] / baseline - 1.0
  let percent = median(ratios) * 100.0
  if not (percent < Inf): return "-"
  result = (if percent >= 0.0: "+" else: "") & formatFloat(percent, ffDecimal, 1) & "%"

proc display(name: string; lhs, rhs: Series; paired: bool) {.raises.} =
  let a = median(lhs)
  let b = median(rhs)
  let pct = if paired: change(lhs, rhs) else: change(@[a], @[b])
  echo name.alignLeft(36), " ", formatFloat(a, ffDecimal, 1).align(9), " ", formatFloat(deviation(lhs, a), ffDecimal,
      1).align(7),
    " ", formatFloat(b, ffDecimal, 1).align(9), " ", formatFloat(deviation(rhs, b), ffDecimal, 1).align(7), " ",
        pct.align(8)

proc verifySettings*(a, b: JsonNode) {.raises.} =
  for repo in Repos:
    require a["pins"][repo].getStr().len > 0 and b["pins"][repo].getStr().len > 0, "Missing revision pin"
  let paired = a.has("arm") or a.has("run_id") or a.has("pair")
  if paired:
    require a["arm"].getStr() == "before" and b["arm"].getStr() == "after", "Expected before and after arms"
    require a["run_id"].getStr().len > 0, "Missing paired run identifier"
    let pair = a["pair"]
    require pair.len == 2 and canonical(pair["before"]) == canonical(a["pins"]) and
      canonical(pair["after"]) == canonical(b["pins"]), "Wrong revision pair"
  else:
    require a["pins"].len == b["pins"].len, "Different revision sets"
    for repo, pin in a["pins"].pairs:
      if repo == "sersir": continue
      require canonical(pin) == canonical(b["pins"][repo]), "Different unpaired adapter pins"
  require a.has("date") and b.has("date") and a.len == b.len, "Different settings"
  for name, value in a.pairs:
    if name notin ["date", "pins"] and not (paired and name == "arm"):
      require canonical(value) == canonical(b[name]), "Different settings: " & name

proc compileRows(path: string; meta: JsonNode): Groups {.raises.} =
  let reps = meta["reps"].positive
  let names = meta["cases"].valuesOf
  let backends = meta["backends"].valuesOf
  require unique(backends) and unique(names) and names.len > 0 and backends.len > 0, "Invalid case matrix"
  result = default(Groups)
  for backend in backends:
    for name in names:
      for phase in phases(meta["suite"].getStr(), name, backend):
        result[backend & "/" & name & "/" & phase] = @[]
  var seen = default(Table[string, bool])
  for row in readRows(path):
    let key = row["backend"] & "/" & row["case"] & "/" & row["phase"]
    let rep = integer(row["rep"])
    let sample = key & "/" & $rep
    require result.hasKey(key) and rep in 1 .. reps and not seen.hasKey(sample), "Unexpected or duplicate sample: " & sample
    for col, value in row:
      if col in ["backend", "case", "phase", "rep"]: continue
      if col == "ms" or col in Tools or col.endsWith("_mib"): discard number(value)
      else: discard counter(value)
    result[key].add row
    seen[sample] = true
  for key, rows in result: require rows.len == reps, "Incomplete sample: " & key

proc series(rows: seq[Fields]; col: string): Series {.raises.} =
  result = newSeq[float](rows.len)
  for row in rows:
    require row.hasKey(col), "Unknown metric: " & col
    result[integer(row["rep"]) - 1] = number(row[col])

proc summary*(cfg: Options) {.raises.} =
  let cols = cfg.list("cols", "n ms mad pluginbuild nimsem hexer arkham cc link new_out".splitWhitespace())
  for path in cfg.paths:
    var tree = readJson(path / "meta.json")
    let groups = compileRows(path, tree.root)
    echo path
    var heading = "build".alignLeft(27)
    for col in cols: heading.add col.align(12)
    echo heading
    for key, rows in groups:
      let parts = key.split('/')
      if cfg.flag("phase") and parts[2] notin cfg.list("phase"): continue
      if cfg.flag("case") and parts[1] notin cfg.list("case"): continue
      var times = series(rows, "ms")
      times.sort()
      var text = key.alignLeft(27)
      for col in cols:
        let value = case col
          of "n": float(rows.len)
          of "low": times[0]
          of "high": times[^1]
          of "mad": deviation(times, median(times))
          else: median(series(rows, col))
        text.add formatFloat(value, ffDecimal, 1).align(12)
      echo text

proc validateOutput*(sigs: var Signatures; row: Fields; allowChanges: bool): string {.raises.} =
  result = row["backend"] & "/" & row["fixture"] & "/" & row["case"]
  let key = if allowChanges: result & "/" & row["version"] else: result
  let signature = row["ops"] & ":" & row["checksum"]
  require row["case"].len > 0 and counter(row["ops"]) > 0, "Invalid runtime row: " & result
  discard number(row["ns"])
  for name in ["allocs", "checksum"]: discard counter(row[name])
  require sigs.checks.getOrDefault(result, signature) == signature, "Changed output: " & result
  require sigs.allocations.getOrDefault(key, row["allocs"]) == row["allocs"], "Allocation count changed: " & result
  sigs.checks[result] = signature
  sigs.allocations[key] = row["allocs"]

const RuntimeCols* = "rep version backend fixture case ns allocs ops checksum"

proc compareRuntime*(path: string; meta: JsonNode; validateOnly = false) {.raises.} =
  let reps = meta["reps"].positive
  let changes = meta.has("compare_allocations") and meta["compare_allocations"].getBool()
  var sigs = default(Signatures)
  var groups = default(OrderedTable[string, Table[string, float]])
  var fixtures = default(Table[string, bool])
  for fixture in meta["fixtures"].items:
    require fixture.kind == JArray and fixture.len == 4, "Invalid fixture"
    var i = 0
    for value in fixture.items:
      if i == 1:
        let name = value.getStr()
        require name.len > 0 and not fixtures.hasKey("c/" & name), "Invalid or duplicate fixture: " & name
        let cases = meta["cases"][name].valuesOf
        require cases.len > 0 and unique(cases) and "" notin cases, "Invalid runtime cases: " & name
        for backend in ["c", "n"]:
          let label = backend & "/" & name
          fixtures[label] = false
          for id in cases: groups[label & "/" & id] = default(Table[string, float])
      inc i
  require fixtures.len > 0, "Missing fixtures"
  require meta["cases"].len * 2 == fixtures.len, "Unexpected fixture in case manifest"
  for row in readRows(path, RuntimeCols):
    let label = row["backend"] & "/" & row["fixture"]
    require fixtures.hasKey(label), "Unexpected fixture: " & label
    fixtures[label] = true
    let key = validateOutput(sigs, row, changes)
    require groups.hasKey(key), "Unexpected runtime case: " & key
    let rep = integer(row["rep"])
    let id = row["version"] & $rep
    require row["version"] in ["before", "after"] and rep in 1 .. reps and not groups[key].hasKey(id),
        "Invalid sample: " & key
    groups[key][id] = number(row["ns"])
  for label, seen in fixtures: require seen, "Missing fixture: " & label
  for key, times in groups:
    require times.len == 2 * reps, "Incomplete sample: " & key
  if validateOnly: return
  for key, times in groups:
    var old, current: Series = @[]
    for rep in 1 .. reps:
      old.add times["before" & $rep]
      current.add times["after" & $rep]
    display(key, old, current, paired = true)
    if changes:
      let a = sigs.allocations[key & "/before"]
      let b = sigs.allocations[key & "/after"]
      if a != b: echo "  allocations per ", sigs.checks[key].split(':')[0], " ops: ", a, " -> ", b

proc compare*(cfg: Options) {.raises.} =
  let col = if cfg.paths.len == 1: "ns/op" else: cfg.opt("column", "ms")
  echo col.alignLeft(36), "    before     MAD     after     MAD   change"
  var a = readJson(cfg.paths[0] / "meta.json")
  if cfg.paths.len == 1:
    compareRuntime(cfg.paths[0], a.root)
  else:
    var b = readJson(cfg.paths[1] / "meta.json")
    verifySettings(a.root, b.root)
    let old = compileRows(cfg.paths[0], a.root)
    let current = compileRows(cfg.paths[1], b.root)
    for key, rows in old:
      if cfg.flag("phase") and key.split('/')[2] notin cfg.list("phase"): continue
      display(key, series(rows, col), series(current[key], col), paired = a.root.has("pair"))
