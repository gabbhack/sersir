## Warm all arms before interleaving complete repetitions. Only time Nimony.
import cases, common, host, metrics, options, std/random

type
  Arm = object
    dir, path, suite: string
    args, cases, backends: Strings
    seeds: Fields
    rng: Rand
  Trial = object
    rep: int
    backend, name: string

proc phases*(suite, name, backend: string): Strings =
  case suite
  of "cold": result = @["cold"]
  of "scale":
    result = @["first", "hit"]
    if not name.startsWith("bare") and not name.startsWith("unused"):
      result.add "miss"
      if name == "flat16": result = result & @["flags", "bodies"]
      if backend == "check": result.add "need"
  else:
    result = @["clean"]
    if not name.startsWith("test-"): result = result & @["noop", "client", "schema"]

proc memos(dir: string): Fields {.raises.} =
  result = default(Fields)
  if not dirExists(dir): return
  # GNU find reports subsecond mtimes, including rewrites with identical bytes.
  let files = command(["find", dir, "-maxdepth", "1", "-name", "*.out.nif", "-printf", "%T@ %p\n"])
  for line in linesOf(files):
    let pair = line.split(' ', 1)
    result[pair[1]] = pair[0]

proc reset(arm: Arm) {.raises.} = discard command(["rm", "-rf", "--", arm.dir / "build"])

proc build(arm: Arm; backend, name: string; expected: Strings): Metrics {.raises.} =
  let dir = arm.dir / "build"
  let before = memos(dir)
  let args = arm.args & @[backend, "-o:build/program", "app.nim"]
  let (text, ns) = invoke(arm.dir, arm.path / "logs" / name, args, 180)
  if backend != "check":
    let actual = linesOf(invoke(arm.dir, "", @[dir / "program"], 10).text)
    require actual == expected, name & ": expected " & expected.join(" ") & ", got " & actual.join(" ")
  var changes: Strings = @[]
  for file, stamp in memos(dir):
    if before.getOrDefault(file) != stamp: changes.add file
  result = default(Metrics)
  result["ms"] = float((ns + 500) div 1000) / 1000.0
  for k, v in profile(text): result[k] = v
  for k, v in outputs(changes): result[k] = v
  for file in walkFiles(dir / "app*.s.nif"):
    result["sem_bytes"] = float(getFileSize(file))
    break
  require result.hasKey("sem_bytes"), name & ": missing semantic output"

proc measure(arm: Arm; trial: Trial; phase: string; expected: Strings): Metrics {.raises.} =
  var cols = @["rep", "backend", "case", "phase"]
  var row = @[$trial.rep, trial.backend, trial.name, phase]
  let name = row.join("-")
  result = build(arm, trial.backend, name, expected)
  if phase == "noop":
    for t in Tools: require result[t & "_n"] == 0, name & ": unexpected rebuild"
  else: require result["nimsem_n"] > 0, name & ": no semantic work"
  if phase notin ["clean", "cold"]:
    require result["pluginbuild_n"] == 0, name & ": unexpected plugin build"
  let csv = arm.path / "raw.csv"
  for key, value in result:
    cols.add key
    row.add(if value == float(int(value)): $int(value) else: $value)
  if not fileExists(csv): writeFile(csv, cols.join(",") & "\n")
  appendLine(csv, row.join(","))
  echo name, " ", row[4], " ms"

proc client(arm: Arm; code: string; i: int): string {.raises.} =
  result = "client" & $i
  writeFile(arm.dir / "app.nim", code & "echo \"" & result & "\"\n")

proc cycle(arm: Arm; trial: Trial) {.raises.} =
  arm.reset()
  let name = trial.name
  if arm.suite == "cold": discard command(["rm", "-rf", "--", arm.dir / "std"])
  if name.startsWith("test-"):
    let tests = arm.dir / (if name == "test-json": "sersir_json" else: "sersir_msgpack") / "tests"
    writeFile(arm.dir / "app.nim", readFile(tests / "tmodels.nim"))
    writeFile(arm.dir / "checkcalls.nim", readFile(tests / "checkcalls.nim"))
    if name == "test-json": writeFile(arm.dir / "sumtypes.nim", readFile(tests / "sumtypes.nim"))
    discard measure(arm, trial, "clean", @[])
    return
  let p = project(name)
  if p.transport.len > 0: writeFile(arm.dir / "transport.nim", p.transport)
  if name == "tiny": writeFile(arm.dir / "stub.nim", "import plugins\nsaveTree createTree()\n")
  if name == "parser":
    writeFile(arm.dir / "stub.nim", """import plugins, nimparser
proc tree(): NifBuilder =
  result = createTree()
  result.addSubtree parseStmt("discard")
saveTree tree()
""")
  writeFile(arm.dir / "domain.nim", p.domain)
  var marker = client(arm, p.app, 0)
  for phase in phases(arm.suite, name, trial.backend):
    if phase == "client": marker = client(arm, p.app, 1)
    if phase == "schema": writeFile(arm.dir / "domain.nim", p.domain & "    retry*: int\n")
    var expected = @["1"]
    for fmt in formats(name):
      if fmt == "Json": expected.add(if phase == "schema": "221:2" else: "211:2")
      else: expected.add(if phase == "schema": "149:2" else: "142:2")
    expected.add marker
    discard measure(arm, trial, phase, expected)

proc scaling(arm: var Arm; trial: Trial) {.raises.} =
  arm.reset()
  let dir = arm.dir / "build"
  let model = scale(trial.name)
  discard command(["cp", "-a", arm.seeds[trial.backend & model.header], dir])
  let initial = memos(dir)
  discard measure(arm, trial, "first", @[client(arm, model.app, 1)])
  var fresh: Strings = @[]
  for file, stamp in memos(dir):
    if not initial.hasKey(file): fresh.add file
  var order = phases("scale", trial.name, trial.backend)[1 .. ^1]
  require ("miss" in order) == (fresh.len > 0), "Unexpected cache state: " & trial.name
  arm.rng.shuffle(order)
  for i, phase in order:
    var evicted = 0
    for file in fresh:
      let remove = case phase
        of "flags": column(operation(file)) == "flag"
        of "bodies": column(operation(file)) in ["read", "write"]
        of "need": header(readFile(file)) == "needtypes"
        else: phase == "miss"
      if remove:
        discard command(["rm", "--", file])
        inc evicted
    let stats = measure(arm, trial, phase, @[client(arm, model.app, i + 2)])
    require stats["new_out"] == float(evicted), trial.name & "-" & phase & ": unexpected plugin outputs"

proc prime(arm: var Arm) {.raises.} =
  if arm.suite == "cold": return
  for backend in arm.backends:
    arm.reset()
    let code = "import std/[opt, tables, assertions]\n" & scale("both16").header
    discard build(arm, backend, "prime-" & backend, @[client(arm, code, 0)])
    if arm.suite == "scale":
      for name in arm.cases:
        let header = scale(name).header
        let key = backend & header
        if not arm.seeds.hasKey(key):
          arm.reset()
          let seed = "seed" & $arm.seeds.len
          discard build(arm, backend, seed, @[client(arm, header, 0)])
          discard command(["mv", arm.dir / "build", arm.dir / seed])
          arm.seeds[key] = arm.dir / seed

proc run*(cfg: Options) {.raises.} =
  let suite = cfg.paths[0]
  let names = case suite
    of "project": Projects
    of "probe": Probes
    of "cold": "plain both"
    of "scale": Scales
    else: ""
  require names.len > 0, "Choose project, cold, probe or scale"
  let extras = if suite == "scale": Directions.splitWhitespace() else: @[]
  let cases = cfg.subset("cases", names.splitWhitespace(), extras)
  let backends = cfg.subset("backends", @["n", "c"], @["check"])
  require not cfg.flag("cc-o0") or backends == @["c"], "--cc-o0 requires --backends c"
  let jobs = cfg.count("jobs", 4)
  let seed = integer(cfg.opt("seed", "303"))
  let reps = cfg.count("reps", 5)
  let exe = compiler()
  let versions = cfg.versions()
  let id = readFile("/proc/sys/kernel/random/uuid").strip()
  var arms: seq[Arm] = @[]
  mkdir(cfg.paths[1], true)
  for name, pins in versions:
    let dir = work() / name
    let path = if name == "single": cfg.paths[1] else: cfg.paths[1] / name
    mkdir(path / "logs")
    cfg.exportSources(dir, pins)
    var args = @[exe, "--silentMake", "--profile", "--report", "--parallelBuild:" & $jobs,
      "--nimcache:" & dir / "build", "--stdcache:" & dir / "std"]
    for repo in Repos: args.add "--path:" & repo & "/src"
    if cfg.flag("cc-o0"): args.add "--opt:none"
    var meta = metadata(exe)
    meta["command"] = strings(args & @["BACKEND", "-o:build/program", "app.nim"]).replace(dir, "$TMP")
    meta["pins"] = quoted(pins)
    meta["suite"] = escapeJson(suite)
    meta["cases"] = strings(cases)
    meta["backends"] = strings(backends)
    meta["jobs"] = $jobs
    meta["seed"] = $seed
    meta["reps"] = $reps
    if versions.len > 1:
      meta["pair"] = versionText(versions)
      meta["run_id"] = escapeJson(id)
      meta["arm"] = escapeJson(name)
    writeFile(path / "meta.json", objectText(meta) & "\n")
    var arm = Arm(path: path, dir: dir, args: args, cases: cases, backends: backends, suite: suite, rng: initRand(seed))
    prime(arm)
    arms.add arm
  for rep in 1 .. reps:
    if rep > 1 and arms.len == 2: swap(arms[0], arms[1])
    for arm in arms.mitems:
      var order: seq[Trial] = @[]
      for backend in backends:
        for name in cases: order.add Trial(rep: rep, backend: backend, name: name)
      arm.rng.shuffle(order)
      for trial in order:
        if suite == "scale": scaling(arm, trial)
        else: cycle(arm, trial)
