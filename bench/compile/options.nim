import common

type Options* = object
  action*: string
  paths*: Strings
  flags: Table[string, Strings]

const
  Roots = "sersir sersir-json sersir-msgpack "
  Refs = Roots & "base-ref core-ref json-ref msgpack-ref base-json-ref base-msgpack-ref "
  Switches = "paired cc-o0 compare-allocations check-only layouts flattenable"
  Lists = "cases backends fixtures managers phase case cols models"

proc parse*(args: Strings): Options {.raises.} =
  require args.len > 0, "Expected a study command"
  result = Options(action: args[0])
  var allowed = ""
  var limit = 1
  case result.action
  of "run":
    allowed = Refs & "paired cc-o0 jobs reps seed cases backends"
    limit = 2
  of "summary":
    allowed = "case phase cols"
    limit = high(int)
  of "compare":
    allowed = "phase column"
    limit = 2
  of "runtime": allowed = Refs & "reps cpu after-scan compare-allocations sersir-postcard postcard-ref base-postcard-ref fixtures"
  of "memory":
    allowed = Roots & "core-ref json-ref msgpack-ref base-core-ref base-json-ref base-msgpack-ref " &
      "paired layouts check-only jobs setup-jobs seed cpu reps build-reps ops backends managers"
  of "memory-report": discard
  of "gcc-probe":
    allowed = Roots
    limit = 0
  of "variants":
    allowed = Refs & "models backends jobs reps flattenable"
    limit = 1
  of "test": limit = 0
  else: fail("Unknown study command: " & result.action)
  var i = 1
  while i < args.len:
    let arg = args[i]
    inc i
    if not arg.startsWith("--"):
      result.paths.add arg
      continue
    let key = arg.substr(2)
    require key in allowed.splitWhitespace() and not result.flags.hasKey(key), "Unexpected or duplicate option: " & arg
    var values: Strings = @[]
    if key notin Switches.splitWhitespace():
      while i < args.len and not args[i].startsWith("--"):
        values.add args[i]
        inc i
        if key notin Lists.splitWhitespace(): break
      require values.len > 0 and unique(values), "Missing or duplicate values for " & arg
    result.flags[key] = values
  let minimum = if result.action in ["summary", "compare"]: 1 else: limit
  require result.paths.len >= minimum and result.paths.len <= limit, "Wrong number of arguments for " & result.action

proc flag*(cfg: Options; name: string): bool = cfg.flags.hasKey(name)
proc list*(cfg: Options; name: string; fallback: Strings = @[]): Strings = cfg.flags.getOrDefault(name, fallback)
proc opt*(cfg: Options; name: string; fallback = ""): string =
  if cfg.flag(name): result = cfg.list(name)[0]
  else: result = fallback

proc count*(cfg: Options; name: string; fallback: int): int {.raises.} =
  result = integer(cfg.opt(name, $fallback))
  require result > 0, "Expected positive --" & name

proc subset*(cfg: Options; name: string; defaults: Strings; extra: Strings = @[]): Strings {.raises.} =
  result = cfg.list(name, defaults)
  for x in result: require x in defaults or x in extra, "Unknown " & name & ": " & x
