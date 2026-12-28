## The study and the offline reader enforce the same independent contracts.
import common, metrics

const
  Baseline* = ["972511a900d7f5092fea60a1cdc347bbaf87feb9", "5dc1052f543586705effe423c3c81c330cb0109f",
    "2f02d9348dd05acfc8532ee6f59508fdf33bdc64"]
  Managers* = ["atomicArc", "arc", "orc", "yrc"]
  Modes* = ["debug", "release", "counted"]
  Phases* = ["clean", "noop", "client", "schema", "first"]
  Columns* = "rep version backend manager mode case ops checksum elapsed_ns allocs peak_kib pending_bytes residual_bytes"
  Operations* = ["core/value", "core/flat", "core/write", "core/tree", "core/encode", "core/fail", "core/owned",
    "core/borrowed",
    "json/value", "json/flat", "json/write", "json/tree", "json/encode", "json/fail", "json/owned", "json/retained",
    "json/borrowed",
    "mp/value", "mp/flat", "mp/write", "mp/tree", "mp/encode", "mp/fail", "mp/owned", "mp/borrowed"]
  Checks* = [8, 8, 10, 202, 308, 13, 40, 40, 8, 8, 266, 202, 654, 11, 136, 136, 136, 8, 8, 334, 202, 684, 11, 136, 136]

type Config* = object
  version*, backend*, manager*, mode*: string

func label*(c: Config): string = [c.version, c.backend, c.manager, c.mode].join("-")
func folder*(c: Config; root: string): string = root / "logs" / c.label
func trial*(rep, name: string): string = rep & "-" & name.replace('/', '-')
func iterations*(name: string; base: int): int =
  if name.endsWith("/value") or name.endsWith("/flat") or name.endsWith("/write") or name in ["core/owned",
      "core/borrowed"]:
    result = base * 10
  else: result = base

proc protocolVersion*(source: string): int {.raises.} =
  for line in source.splitLines():
    var decl = line.strip()
    if decl.startsWith("const "): decl = decl.substr(6)
    let parts = decl.split('=')
    if parts.len == 2 and parts[0].strip() == "SersirProtocolVersion*":
      let version = parts[1].strip()
      require version in ["1", "2", "3", "4"], "Unrecognized protocol: " & version
      return integer(version)
  fail("Missing protocol version")

proc usesExceptions*(source: string): bool {.raises.} =
  protocolVersion(source) != 1

proc requiresFlattenable*(source: string): bool {.raises.} =
  protocolVersion(source) >= 4

proc checkDependencies*(c: Config; deps: string; system = ""; counter = "") {.raises.} =
  for manager in Managers:
    let name = "/" & manager.toLowerAscii() & ".nim\""
    let selected = manager == c.manager
    require ("/std/system" & name in deps) == selected and ("/counter" & name in deps) == (selected and c.mode ==
        "counted"),
      "Wrong manager dependencies: " & c.label
    if selected and system.len > 0:
      require "\"" & system & name in deps and ("\"" & counter & name in deps) == (c.mode == "counted"), "Unexpected library path"

proc transcript*(c: Config; text: string): Strings {.raises.} =
  let lines = linesOf(text)
  require lines.len > 0 and lines[0] == ["build", c.backend, c.manager, c.mode].join(" "), "Wrong build: " & c.label
  result = lines[1 .. ^1]

proc validateCheck*(lines: Strings; manager: string) {.raises.} =
  require lines.len == 18 + Operations.len, "Unexpected preflight output"
  var i = 0
  for n in [1, 8192]:
    for fmt in 0 .. 2:
      for failure in 0 .. 2:
        let prefix = ["cleanup", $fmt, $failure, $n].join(" ") & " "
        let fields = lines[i].splitWhitespace()
        require lines[i].startsWith(prefix) and fields.len == 6, lines[i]
        let prompt = integer(fields[4])
        let final = integer(fields[5])
        require prompt >= 0 and prompt <= final and final == n * 2 and (manager == "yrc" or prompt == final), lines[i]
        inc i
  for j, name in Operations:
    let line = lines[i + j]
    let fields = line.split(' ')
    require fields.len == 7 and line.startsWith("sample " & name & " 4096 " & $(4096 * Checks[j]) & " 0 ") and fields[
        6] == "0", line
    discard integer(fields[5])

proc parseSample*(lines: Strings; mode, name: string; ops: int): Fields {.raises.} =
  require lines.len == 2 and ops > 0, "Missing sample or peak RSS: " & name
  let fields = lines[0].splitWhitespace()
  let peak = lines[1].splitWhitespace()
  let index = Operations.find(name)
  require index >= 0 and fields.len == 7 and lines[0].startsWith("sample " & name & " " & $ops & " " & $(ops * Checks[
      index]) & " "), lines[0]
  require peak.len == 3 and peak[0] == "VmHWM:" and peak[2] == "kB" and integer(peak[1]) > 0, lines[1]
  let metric = integer(fields[4])
  require integer(fields[6]) == 0 and metric >= 0, lines[0]
  result = default(Fields)
  result["ops"] = $ops
  result["checksum"] = fields[3]
  result["pending_bytes"] = $integer(fields[5])
  result["residual_bytes"] = "0"
  if mode == "counted":
    require name != "core/flat" or metric >= ops, "Inactive allocation counter"
    result["allocs"] = $metric
  else:
    require mode == "release" and metric > 0, lines[0]
    result["elapsed_ns"] = $metric
    result["peak_kib"] = peak[1]

proc validateBuild*(phase: string; stats: Metrics; lines: Strings) {.raises.} =
  if phase == "noop":
    for key, value in stats: require value == 0, "Unexpected rebuild: " & key
  else:
    require stats["nimsem_n"] > 0 and (phase == "clean" or stats["pluginbuild_n"] == 0), "Unexpected jobs: " & phase
  let wires = if phase == "schema": @["221:2", "149:2"] else: @["211:2", "142:2"]
  let marker = if phase in ["client", "schema"]: "client1" else: "client0"
  require lines == @["1"] & wires & @[marker], "Wrong consumer output: " & phase
