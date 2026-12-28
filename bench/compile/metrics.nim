## nifmake profiles and the pinned compiler's little-endian BIF v5 envelope.
import common, std/varints

const
  Tools* = ["pluginbuild", "nimsem", "hexer", "dceLive", "dceEmit", "arkham", "lengc", "cc", "link"]
  Counters = "new_out out_bytes need defer flag marker derive binding key_literal write read body_bytes stdops"

type Metrics* = OrderedTable[string, float]

proc mib(value, unit: string): float {.raises.} =
  require unit in ["GiB", "MiB"], "Unexpected RSS unit: " & unit
  result = number(value) * (if unit == "GiB": 1024.0 else: 1.0)

proc profile*(log: string; optimize = false): Metrics {.raises.} =
  require "--- nifmake profile ---" in log and "nifmake-report" in log, "Missing nifmake profile/report"
  var tools = @Tools
  if optimize: tools.add "optimize"
  result = default(Metrics)
  for name in tools:
    result[name] = 0.0
    result[name & "_n"] = 0.0
    result[name & "_mib"] = 0.0
  result["rss_bound_mib"] = 0.0
  var reported = default(Table[string, int])
  for line in log.splitLines():
    let parts = line.splitWhitespace()
    if line.startsWith("nifmake-report "):
      var total = 0
      for i in 1 ..< parts.len:
        let fields = parts[i].split('=')
        require fields.len == 2, line
        let n = counter(fields[1])
        if fields[0] == "total": total -= n
        else:
          total += n
          reported[fields[0]] = reported.getOrDefault(fields[0]) + n
      require total == 0, "Inconsistent report: " & line
    elif line.startsWith("    ") and parts.len >= 4 and parts[3] == "invocations)":
      let name = parts[0]
      require name in tools and parts[1].endsWith('s') and parts[2].startsWith("("), "Unexpected job: " & line
      result[name] += float(int(number(parts[1][0 .. ^2]) * 1000.0 + 0.5))
      result[name & "_n"] += float(counter(parts[2][1 .. ^1]))
      if parts.len >= 7 and parts[4] == "peak":
        let key = name & "_mib"
        result[key] = max(result[key], mib(parts[5], parts[6]))
    elif line.startsWith("  concurrent RSS: ") and parts.len >= 4:
      result["rss_bound_mib"] = max(result["rss_bound_mib"], mib(parts[2], parts[3]))
  for name, count in reported:
    require float(count) <= result.getOrDefault(name & "_n"), "Profile disagrees with report: " & name

proc little(data: string; pos, width: int): int {.raises.} =
  require pos >= 0 and pos + width <= data.len, "Truncated BIF token"
  result = 0
  for i in 0 ..< width: result = result or (ord(data[pos + i]) shl (8 * i))

proc size(data: string; pos: var int; limit: int): int {.raises.} =
  var bytes = default(array[maxVarIntLen, byte])
  let n = min(maxVarIntLen, limit - pos)
  for i in 0 ..< n: bytes[i] = byte(data[pos + i])
  var value = 0'u64
  let width = readVu64(bytes, value)
  require width > 0 and width <= n and value <= uint64(high(int)), "Invalid BIF varint"
  pos += width
  result = int(value)

proc entry(data: string; pos: var int; limit: int): string {.raises.} =
  let n = size(data, pos, limit)
  require n <= limit - pos, "Truncated BIF string pool"
  result = data.substr(pos, pos + n - 1)
  pos += n

proc payload(data: string; pos: var int; limit: int): int {.raises.} =
  result = little(data, pos, 4) shr 4
  pos += 4
  if pos < limit and (ord(data[pos]) and 15) == 10:
    result = result or ((little(data, pos, 4) shr 4) shl 28)
    pos += 4

proc header*(data: string; request = false): string {.raises.} =
  ## Only follow token references. Pool contents can include unrelated user names.
  require data.startsWith("NIFBIN\x00\x05"), "Expected BIF v5"
  let limit = little(data, 8, 8)
  require limit >= 16 and limit < data.len, "Invalid BIF index offset"
  var cursor = 16
  let count = size(data, cursor, limit)
  let tags = size(data, cursor, limit)
  let strings = size(data, cursor, limit)
  discard size(data, cursor, limit)
  discard size(data, cursor, limit)
  var pos = (cursor + 3) and not 3
  require pos <= limit and count <= (limit - pos) div 4, "Invalid BIF token count"
  let stop = pos + 4 * count
  cursor = stop
  var names: Strings = @[]
  for i in 0 ..< tags: names.add entry(data, cursor, limit)
  while pos < stop and (ord(data[pos]) and 15) == 9:
    let bits = payload(data, pos, stop)
    while pos < stop and (ord(data[pos]) and 15) in [10, 11]: pos += 4
    let id = bits and 511
    let finish = pos + 4 * (bits shr 9)
    require id >= 1 and id <= tags and finish <= stop, "Invalid BIF tag or subtree length"
    let tag = names[id - 1]
    if tag in ["unusedname", "dependency"]:
      pos = finish
      continue
    if not request: return tag
    require tag == "stmts" and pos < finish and (ord(data[pos]) and 15) == 8, "Expected (stmts IDENT ...)"
    let ident = payload(data, pos, finish)
    let index = ident shr 1
    require (ident and 1) == 0 and index >= 1 and index <= strings, "Expected pooled plugin identifier"
    for i in 1 ..< index: discard entry(data, cursor, limit)
    return entry(data, cursor, limit)
  require not request, "Missing plugin call"
  result = "" # single atom or empty final expansion

proc column*(name: string): string {.raises.} =
  case name
  of "writeFlag", "readFlag": result = "flag"
  of "ssWriteBody", "ssEnumWrite": result = "write"
  of "ssReadBody", "ssReadBodyWith", "ssEnumRead": result = "read"
  of "ssBindExpr", "ssCheckBinding", "ssCheckVia", "ssCheckViaCycle": result = "binding"
  of "ssHasMarker": result = "marker"
  of "keyLiteral": result = "key_literal"
  of "ssRegister", "ssPlanDump", "deriveSerde", "deriveSerialize", "deriveDeserialize": result = "derive"
  of "optSome", "tableLookup", "tableStore": result = "stdops"
  else: fail("Unrecognized plugin input: " & name)

proc operation*(file: string): string {.raises.} =
  result = header(readFile(file[0 .. ^9] & ".in.nif"), true)
  discard column(result)

proc outputs*(paths: Strings): Metrics {.raises.} =
  result = default(Metrics)
  for col in Counters.splitWhitespace(): result[col] = 0.0
  result["new_out"] = float(paths.len)
  for file in paths:
    let col = column(operation(file))
    let data = readFile(file)
    result["out_bytes"] += float(data.len)
    case header(data)
    of "needtypes": result["need"] += 1.0
    of "deferexpansion": result["defer"] += 1.0
    else:
      result[col] += 1.0
      if col in ["read", "write"]: result["body_bytes"] += float(data.len)
