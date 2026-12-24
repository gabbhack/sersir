## Validate the saved logs independently. Pair by repetition, never by row order.
import common, evidence, metrics, reports

type
  Data = Table[string, Series]
  Study = object
    versions, managers, backends: Strings
    reps, buildReps, base: int
    data: Data

const
  Sizes = ["body B", "out B", "exe B", "requests"]
  Counters = ["body_bytes", "out_bytes", "binary_bytes", "need"]

proc validateMeta(meta: JsonNode): Study {.raises.} =
  require meta["nimony"].getStr() == Revision and meta["phases"].valuesOf == @Phases, "Different fixture or compiler"
  result = Study(reps: meta["reps"].positive, buildReps: meta["build_reps"].positive, backends: meta[
      "backends"].valuesOf,
    managers: meta["managers"].valuesOf, base: meta["ops"]["core/tree"].positive)
  discard meta["jobs"].positive
  for arm, pins in meta["versions"].pairs:
    result.versions.add arm
    require pins.kind == JObject and pins.len == Repos.len, "Expected full revision triplet"
    for repo in Repos: require pins[repo].getStr().isHex(40), "Invalid pin: " & repo
  require result.versions == @["single"] or result.versions == @["before", "after"] or
    result.versions == @["before", "after", "layouts"], "Unexpected versions"
  if "layouts" in result.versions:
    require canonical(meta["versions"]["layouts"]) == canonical(meta["versions"]["after"]), "Different layout pins"
  require result.managers.len > 0 and result.backends.len > 0 and unique(result.managers) and unique(result.backends), "Invalid matrix"
  for manager in result.managers: require manager in Managers, "Unexpected manager: " & manager
  for backend in result.backends: require backend in ["c", "n"], "Unexpected backend: " & backend
  for field in ["ops", "checks"]: require meta[field].len == Operations.len, "Wrong fixture: " & field
  for i, name in Operations:
    require meta["ops"][name].positive == iterations(name, result.base) and meta["checks"][name].positive == Checks[i], name
  for field in ["date", "command", "system", "cpu", "compiler", "cc"]:
    require meta[field].getStr().strip().len > 0, "Missing " & field
  for field in ["binaries", "harness", "collectors"]:
    let hashes = meta[field]
    require hashes.kind == JObject and hashes.len > 0, "Empty " & field
    for k, v in hashes.pairs: require v.getStr().isHex(64), "Bad digest: " & k

func key(c: Config; name, metric: string): string = [c.version, c.backend, c.manager, name, metric].join(":")

proc record(s: var Study; c: Config; name, metric: string; rep: int; value: float) {.raises.} =
  let id = key(c, name, metric)
  if not s.data.hasKey(id):
    let count = if name == "runtime": 1 elif name.startsWith("build/"): s.buildReps else: s.reps
    s.data[id] = newSeq[float](count)
  s.data[id][rep - 1] = value

proc sizes(s: var Study; c: Config; file, name: string; rep: int) {.raises.} =
  var tree = readJson(file & ".sizes")
  let info = tree.root
  require info["sha256"].getStr().isHex(64) and info["body_bytes"].positive <= info["out_bytes"].positive,
      "Bad sizes: " & file
  for i, metric in Sizes: s.record(c, name, metric, rep, float(info[Counters[i]].positive))

proc profileFor(c: Config; file: string): Metrics {.raises.} =
  checkDependencies(c, readFile(file & ".deps"))
  result = profile(readFile(file & ".build"), true)

proc logs(s: var Study; root: string; c: Config) {.raises.} =
  let path = c.folder(root)
  discard c.profileFor(path / "check")
  validateCheck(c.transcript(readFile(path / "check")), c.manager)
  let layouts = "layouts" in s.versions
  var actual: Strings = @[]
  for line in linesOf(readFile(path / "commands")):
    if line.strip().len == 0: continue
    actual.add line.splitWhitespace()[0]
    if layouts and ".build " in line:
      require ("-d:sersirLayouts " in line) == (c.version == "layouts"), "Wrong layout: " & line
  var names = @["check.build", "check"]
  if c.mode == "counted":
    names.add "control-core-flat"
    discard parseSample(c.transcript(readFile(path / "control-core-flat")), c.mode, "core/flat", 4096)
  if c.mode == "release":
    discard c.profileFor(path / "seed")
    names = names & @["seed.build", "seed"]
    require c.transcript(readFile(path / "seed")) == @["1"], "Bad seed"
    if layouts: s.sizes(c, path / "check", "runtime", 1)
    for rep in 1 .. s.buildReps:
      for phase in Phases:
        let name = trial($rep, phase)
        names.add name & ".build"
        names.add name
        validateBuild(phase, c.profileFor(path / name), c.transcript(readFile(path / name)))
        if layouts and phase == "clean": s.sizes(c, path / name, "build/clean", rep)
  if c.mode != "debug":
    for rep in 1 .. s.reps:
      for name in Operations: names.add trial($rep, name)
  actual.sort()
  names.sort()
  require names == actual, "Incomplete command log: " & path

proc readStudy(root: string; meta: JsonNode): Study {.raises.} =
  let matrix = validateMeta(meta)
  result = matrix
  for arm in matrix.versions:
    for backend in matrix.backends:
      for manager in matrix.managers:
        for mode in Modes: result.logs(root, Config(version: arm, backend: backend, manager: manager, mode: mode))
  let builds = result.buildReps * Phases.len
  let total = result.versions.len * result.backends.len * result.managers.len * (builds + result.reps * 2 *
      Operations.len)
  var seen = default(Table[string, bool])
  for row in readRows(root, Columns):
    let c = Config(version: row["version"], backend: row["backend"], manager: row["manager"], mode: row["mode"])
    let name = row["case"]
    let rep = integer(row["rep"])
    let id = c.label & ":" & name & ":" & $rep
    require c.version in result.versions and c.manager in result.managers and c.backend in result.backends and
      not seen.hasKey(id), "Unexpected or duplicate sample: " & id
    seen[id] = true
    if name.startsWith("build/"):
      require name.substr(6) in Phases and c.mode == "release" and rep in 1 .. result.buildReps and integer(row[
          "elapsed_ns"]) > 0, id
      for key in ["ops", "checksum", "allocs", "peak_kib", "pending_bytes", "residual_bytes"]: require row[key] == "", id
      result.record(c, name, "ms", rep, float(integer(row["elapsed_ns"])) / 1e6)
    else:
      require name in Operations and c.mode in ["release", "counted"] and rep in 1 .. result.reps, id
      let ops = iterations(name, result.base)
      let text = readFile(c.folder(root) / trial($rep, name))
      let actual = parseSample(c.transcript(text), c.mode, name, ops)
      for key in Columns.splitWhitespace()[6 .. ^1]:
        require row[key] == actual.getOrDefault(key), "Sample disagrees with log: " & id & " " & key
      if c.mode == "counted": result.record(c, name, "alloc/op", rep, number(row["allocs"]) / float(ops))
      else:
        result.record(c, name, "ns/op", rep, number(row["elapsed_ns"]) / float(ops))
        result.record(c, name, "peak KiB", rep, number(row["peak_kib"]))
        result.record(c, name, "pending B", rep, number(row["pending_bytes"]))
  require seen.len == total, "Missing " & $(total - seen.len) & " samples"

func short(x: float): string =
  # ffDefault with explicit precision retains trailing zeroes; match %.8g.
  let parts = formatFloat(x, ffDefault, 8).split('e')
  result = parts[0]
  if '.' in result:
    while result.endsWith('0'): result.setLen(result.len - 1)
    if result.endsWith('.'): result.setLen(result.len - 1)
  if parts.len == 2: result.add "e" & parts[1]

proc spread*(xs: Series): string {.raises.} =
  var ordered = xs
  ordered.sort()
  result = short(median(ordered))
  if ordered[0] != ordered[^1]: result.add " [" & short(ordered[0]) & ", " & short(ordered[^1]) & "]"

proc delta*(a, b: Series): Series {.raises.} =
  require a.len == b.len, "Unpaired samples"
  result = @[]
  for i, value in a: result.add b[i] - value

proc table(s: Study; backend, metric: string; names: Strings) {.raises.} =
  echo "\n### ", backend, " · ", metric, "\n"
  echo "| Case | Version | ", s.managers.join(" | "), " |"
  echo "|---|---|", repeat("---:|", s.managers.len)
  for name in names:
    for row in 0 ..< 2 * s.versions.len - 1:
      let diff = row >= s.versions.len
      let i = if diff: row - s.versions.len + 1 else: row
      let label = if not diff: s.versions[i] elif i == 1: "Δ" else: "Projection Δ"
      var cells: Strings = @[]
      for manager in s.managers:
        var c = Config(version: s.versions[i], backend: backend, manager: manager)
        var values = s.data[key(c, name, metric)]
        if diff:
          c.version = s.versions[i - 1]
          values = delta(s.data[key(c, name, metric)], values)
        cells.add spread(values)
      echo "| ", name, " | ", label, " | ", cells.join(" | "), " |"

proc memoryReport*(root: string; validateOnly = false) {.raises.} =
  var tree = readJson(root / "meta.json")
  let s = readStudy(root, tree.root)
  if validateOnly: return
  echo "Stock builds n=", s.buildReps, "; timing, RSS and separate counters n=", s.reps,
    " each. Median [min, max]; singleton = constant. Paired Δ = after − before by repetition."
  let layouts = "layouts" in s.versions
  if layouts: echo "Projection Δ = layouts − after. Sizes: runtime executable n=1; clean project n=build_reps."
  for version, pins in tree.root["versions"].pairs:
    var refs: Strings = @[]
    for k, v in pins.pairs: refs.add k & " `" & v.getStr() & "`"
    echo "\n", version, ": ", refs.join(", ")
  var phases: Strings = @[]
  for phase in Phases: phases.add "build/" & phase
  for backend in s.backends:
    table(s, backend, "ms", phases)
    if layouts:
      for metric in Sizes: table(s, backend, metric, @["build/clean", "runtime"])
    for metric in ["ns/op", "alloc/op", "peak KiB", "pending B"]: table(s, backend, metric, @Operations)
