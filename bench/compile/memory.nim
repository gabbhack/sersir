## Untimed, optionally parallel preflight; strictly serial, interleaved samples.
import cases, common, evidence, host, metrics, options, std/[osproc, random]

type
  Setup = object
    path, exe: string
    pin: Strings
    jobs: int
  Build = object
    config: Config
    dir, log, system: string
    args, pin: Strings

func build(s: Setup; c: Config; root: string): Build =
  let src = root / c.version
  let dir = src / c.backend / c.manager / c.mode
  let mm = if c.mode == "counted": "./counter/" & c.manager.toLowerAscii() & ".nim" else: c.manager
  var args = @[s.exe, "--silentMake", "--profile", "--report", "--parallelBuild:" & $s.jobs,
    "--nimcache:" & dir / "build", "--stdcache:" & dir / "std", "--depfile:" & dir / "deps", "--mm:" & mm]
  if c.mode != "debug": args.add "-d:release"
  if c.version == "layouts": args.add "-d:sersirLayouts"
  if c.mode == "counted": args.add "-d:nimTypeNames"
  for repo in Repos: args.add "--path:" & src / repo / "src"
  args.add "--path:" & src / "sersir/tests"
  args.add c.backend
  result = Build(config: c, dir: dir, log: c.folder(s.path), system: s.exe.parentDir.parentDir / "lib/std/system",
      args: args, pin: s.pin)

proc logged(b: Build; name: string; args: Strings): tuple[text: string; ns: int] {.raises.} =
  appendLine(b.log / "commands", [name, b.dir, b.dir / "xdg", shell(args)].join(" "))
  result = invoke(b.dir, b.log / name, args)

proc compile(b: Build; name: string): tuple[ns: int; stats: Metrics] {.raises.} =
  let deps = b.dir / "deps"
  if fileExists(deps): discard command(["rm", "--", deps])
  let target = if name == "check": @["-o:runtime", "app.nim"] else: @["-o:program", "client.nim"]
  let (text, ns) = b.logged(name & ".build", b.args & target)
  let files = readFile(deps)
  checkDependencies(b.config, files, b.system, b.dir / "counter")
  writeFile(b.log / (name & ".deps"), files)
  result = (ns, profile(text, true))

proc execute(b: Build; name: string; args: Strings): Strings {.raises.} =
  result = b.config.transcript(b.logged(name, b.pin & args).text)

proc sizes(b: Build; name, exe: string) {.raises.} =
  var paths: Strings = @[]
  for path in walkFiles(b.dir / "build/*.out.nif"): paths.add path
  var info = default(Fields)
  for k, v in outputs(paths): info[k] = $int(v)
  info["binary_bytes"] = $getFileSize(b.dir / exe)
  info["sha256"] = escapeJson(digest(b.dir / exe))
  writeFile(b.log / (name & ".sizes"), objectText(info) & "\n")

proc sample(b: Build; rep, name: string; ops: int): Fields {.raises.} =
  let lines = b.execute(trial(rep, name), @["./runtime", name, $ops])
  result = parseSample(lines, b.config.mode, name, ops)

const Client = "import std/syncio\ninclude identity\n"

proc gate(b: Build) {.raises.} =
  echo "Verify ", b.config.label
  mkdir(b.dir, true)
  mkdir(b.log, true)
  for file in walkFiles(here() / "mm/*.nim"): writeFile(b.dir / file.extractFilename, readFile(file))
  let mode = b.config.mode
  if mode == "counted":
    let name = b.config.manager.toLowerAscii()
    mkdir(b.dir / "counter")
    writeFile(b.dir / "counter" / (name & ".nim"), "include std/system/" & name &
      "\nproc allocations*(): int = getMemCounters(allocator)[0]\n")
  discard b.compile("check")
  validateCheck(b.execute("check", @["./runtime", "check"]), b.config.manager)
  if mode == "counted": discard b.sample("control", "core/flat", 4096)
  if mode == "release":
    b.sizes("check", "runtime")
    discard command(["rm", "-rf", "--", b.dir / "build"])
    let protocol = readFile(work() / b.config.version / "sersir/src/sersir/protocol.nim")
    let p = project("imports", layouts = b.config.version == "layouts", flattenable = requiresFlattenable(protocol))
    writeFile(b.dir / "domain.nim", p.domain)
    writeFile(b.dir / "client.nim", Client & p.app)
    discard b.compile("seed")
    require b.execute("seed", @["./program"]) == @["1"], "Bad seed"
    discard command(["mv", b.dir / "build", b.dir / "seed"])
    discard command(["cp", "-p", b.dir / "domain.nim", b.dir / "original"])

proc logRow(csv: string; c: Config; rep, name: string; values: Fields) {.raises.} =
  var row = @[rep, c.version, c.backend, c.manager, c.mode, name]
  for key in Columns.splitWhitespace()[6 .. ^1]: row.add values.getOrDefault(key)
  appendLine(csv, row.join(","))

proc builds(b: Build; csv, rep: string) {.raises.} =
  let protocol = readFile(work() / b.config.version / "sersir/src/sersir/protocol.nim")
  let p = project("both", usesExceptions(protocol), b.config.version == "layouts", requiresFlattenable(protocol))
  let cache = b.dir / "build"
  for phase in Phases:
    if phase in ["clean", "first"]:
      discard command(["rm", "-rf", "--", cache])
      if phase == "first": discard command(["cp", "-a", b.dir / "seed", cache])
      discard command(["cp", "-p", b.dir / "original", b.dir / "domain.nim"])
    if phase == "schema": writeFile(b.dir / "domain.nim", p.domain & "    retry*: int\n")
    if phase notin ["noop", "schema"]:
      let marker = if phase == "client": "1" else: "0"
      writeFile(b.dir / "client.nim", Client & p.app & "echo \"client" & marker & "\"\n")
    let name = trial(rep, phase)
    let (ns, stats) = b.compile(name)
    validateBuild(phase, stats, b.execute(name, @["./program"]))
    if phase == "clean": b.sizes(name, "program")
    var values = default(Fields)
    values["elapsed_ns"] = $ns
    logRow(csv, b.config, rep, "build/" & phase, values)

proc settings(cfg: Options): Setup {.raises.} =
  result = Setup(path: absolutePath(cfg.paths[0]), exe: compiler(), pin: taskset(cfg), jobs: cfg.count("jobs", 4))

proc saveMeta(s: Setup; cfg: Options; versions: Versions; backends, managers: Strings; reps, builds, base,
    seed: int) {.raises.} =
  let system = s.exe.parentDir.parentDir / "lib/std/system"
  let upstream = system / "upstream"
  require readFile(system / "upstream.commit").splitWhitespace()[0] == readFile(upstream / "upstream.fetched").strip(),
    "Rebuild Nimony with its pinned collectors"
  var meta = metadata(s.exe)
  meta["command"] = escapeJson(shell(@[here() / "study.sh"] & commandLineParams()))
  meta["runtime_cpu"] = cfg.opt("cpu", "null")
  meta["collectors"] = quoted(hashes(upstream, "*.nim"))
  var sources = hashes(here(), "*.nim")
  for name, hash in hashes(here() / "mm", "*.nim", "mm/"): sources[name] = hash
  sources["study.sh"] = digest(here() / "study.sh")
  meta["harness"] = quoted(sources)
  meta["versions"] = versionText(versions)
  meta["backends"] = strings(backends)
  meta["managers"] = strings(managers)
  meta["jobs"] = $s.jobs
  meta["seed"] = $seed
  meta["build_reps"] = $builds
  meta["reps"] = $reps
  meta["phases"] = strings(Phases)
  var ops, checks: Fields = default(Fields)
  for i, name in Operations:
    checks[name] = $Checks[i]
    ops[name] = $iterations(name, base)
  meta["checks"] = objectText(checks)
  meta["ops"] = objectText(ops)
  writeFile(s.path / "meta.json", objectText(meta) & "\n")

proc wait(children: var seq[Process]) {.raises.} =
  var ok = true
  for child in children:
    if child.waitForExit() != 0: ok = false
    child.close()
  children.setLen(0)
  require ok, "Memory preflight failed"

proc preflight(cfg: Options; setup: Setup; arms, backends, managers: Strings): bool {.raises.} =
  let jobs = cfg.count("setup-jobs", 1)
  var children: seq[Process] = @[]
  let worker = getEnv("SERSIR_PREFLIGHT")
  for version in arms:
    for backend in backends:
      for manager in managers:
        for mode in Modes:
          let c = Config(version: version, backend: backend, manager: manager, mode: mode)
          if worker == c.label:
            gate(build(setup, c, work()))
            return false
          if worker.len != 0: continue
          if jobs == 1: gate(build(setup, c, work()))
          else:
            let args = @["SERSIR_PREFLIGHT=" & c.label, getAppFilename()] & commandLineParams()
            children.add startProcess("env", args = args, options = {poParentStreams, poUsePath})
            if children.len == jobs: wait(children)
  require worker.len == 0, "Unknown preflight configuration"
  wait(children)
  result = true

proc memory*(cfg: Options) {.raises.} =
  let s = settings(cfg)
  let outdir = command(["realpath", "-m", s.path])
  require outdir.startsWith(here() / "out" & "/"), "Write new runs under bench/compile/out/"
  let backends = cfg.subset("backends", @["c", "n"])
  let managers = cfg.subset("managers", @Managers)
  let seed = integer(cfg.opt("seed", "403"))
  let reps = cfg.count("reps", 5)
  let buildReps = cfg.count("build-reps", 3)
  let base = cfg.count("ops", 100000)
  var arms = if cfg.flag("paired"): @["before", "after"] else: @["single"]
  if cfg.flag("layouts"): arms.add "layouts"
  if getEnv("SERSIR_PREFLIGHT").len == 0:
    let pins = cfg.versions(Baseline)
    mkdir(outdir, true)
    for version, refs in pins: cfg.exportSources(work() / version, refs)
    saveMeta(s, cfg, pins, backends, managers, reps, buildReps, base, seed)
  if not preflight(cfg, s, arms, backends, managers) or cfg.flag("check-only"): return
  let csv = s.path / "raw.csv"
  writeFile(csv, Columns.replace(' ', ',') & "\n")
  var rng = initRand(seed)
  for kind in ["build", "release", "counted"]:
    let count = if kind == "build": buildReps else: reps
    let names = if kind == "build": @["project"] else: @Operations
    for rep in 1 .. count:
      echo kind, " ", rep, "/", count
      var order: seq[tuple[backend, manager, name: string]] = @[]
      for backend in backends:
        for manager in managers:
          for name in names: order.add (backend, manager, name)
      rng.shuffle(order)
      for (backend, manager, name) in order:
        for i in 0 ..< arms.len:
          let arm = arms[(i + rep - 1) mod arms.len]
          let mode = if kind == "counted": kind else: "release"
          let c = Config(version: arm, backend: backend, manager: manager, mode: mode)
          let b = build(s, c, work())
          if kind == "build": b.builds(csv, $rep)
          else: logRow(csv, c, $rep, name, b.sample($rep, name, iterations(name, base)))
