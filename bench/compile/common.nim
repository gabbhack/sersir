## Shared evidence format for local studies. A failed gate aborts the run.
import std/[algorithm, envvars, json, os, osproc, parseutils, strutils, syncio, tables]
export algorithm, envvars, json, os, strutils, syncio, tables

type
  Strings* = seq[string]
  Fields* = OrderedTable[string, string]

const
  Revision* = "e5cbbd7794d574cfa4be22057ba1f9c851d80b74"
  Repos* = ["sersir", "sersir_json", "sersir_msgpack"]
  Pins* = ["04bd9c8718e2cd415cfd23434e9f70331131fe33", "dee690a24fd93d781e7d66ad1a7637ca4a903ec2",
    "10e800b4807b3c09a75a87f027ece8dbb9b6b243"]

var problem* {.threadvar.}: string

proc fail*(msg: string) {.raises, noreturn.} =
  problem = msg
  raise ErrorCode.ValueError

template require*(ok, message: untyped) {.untyped.} =
  if not (ok): fail(message)

proc integer*(s: string): int {.raises.} =
  result = 0
  require s.len > 0 and '_' notin s and parseutils.parseInt(s, result) == s.len, "Expected integer: " & s

proc counter*(s: string): int {.raises.} =
  require s.len > 0 and s[0] in {'0'..'9'}, "Expected nonnegative counter: " & s
  result = integer(s)

proc number*(s: string): float {.raises.} =
  # parseFloat accepts Nim separators, special values and overflow to infinity.
  # Evidence uses nonnegative decimal measurements, optionally with an exponent.
  result = 0.0
  require s.len > 0 and s[0] in {'0'..'9'} and s[^1] in {'0'..'9'} and '_' notin s and
    parseutils.parseFloat(s, result) == s.len and result >= 0.0 and result < Inf,
    "Expected finite nonnegative measurement: " & s

func unique*(xs: openArray[string]): bool =
  for i, x in xs:
    for j in 0 ..< i:
      if x == xs[j]: return false
  result = true

func isHex*(s: string; width: int): bool =
  if s.len != width: return false
  for c in s:
    if c notin {'0'..'9', 'a'..'f'}: return false
  result = true

proc here*(): string = getEnv("STUDY_DIR")
proc work*(): string = getEnv("STUDY_TMP")

func shell*(args: openArray[string]): string =
  result = ""
  for s in args:
    if result.len > 0: result.add ' '
    result.add quoteShellPosix(s)

proc command*(args: openArray[string]; cwd = ""): string {.raises.} =
  let (text, status) = execCmdEx(shell(args), workingDir = cwd)
  require status == 0, shell(args) & " failed: " & text
  result = text.strip()

proc appendLine*(path, text: string) {.raises.} =
  let f = open(path, fmAppend)
  f.writeLine(text)
  f.close()

proc linesOf*(s: string): Strings =
  result = s.splitLines()
  if result.len > 0 and result[^1] == "": result.setLen(result.len - 1)

func arrayText*(xs: openArray[string]): string =
  "[" & xs.join(",") & "]"

func strings*(xs: openArray[string]): string =
  var values: Strings = @[]
  for x in xs: values.add escapeJson(x)
  result = arrayText(values)

func objectText*(fields: Fields): string =
  var values: Strings = @[]
  for k, v in fields: values.add escapeJson(k) & ":" & v
  result = "{" & values.join(",") & "}"

func quoted*(fields: Fields): string =
  var values: Fields = default(Fields)
  for k, v in fields: values[k] = escapeJson(v)
  result = objectText(values)

proc readJson*(file: string): JsonTree {.raises.} =
  require fileExists(file), "Missing file: " & file
  result = parseFile(file)
  require not result.hasError and result.root.kind == JObject, "Invalid metadata: " & file

proc has*(node: JsonNode; key: string): bool =
  if node.kind == JObject:
    for name, value in node.pairs:
      if name == key: return true
  result = false

proc `[]`*(node: JsonNode; key: string): JsonNode {.raises.} =
  if node.kind == JObject:
    for name, value in node.pairs:
      if name == key: return value
  fail("Missing metadata: " & key)

proc valuesOf*(node: JsonNode): Strings {.raises.} =
  result = @[]
  require node.kind == JArray, "Expected a list"
  for value in node.items:
    require value.kind == JString, "Expected a string"
    result.add value.getStr()

proc positive*(node: JsonNode): int {.raises.} =
  result = int(node.getInt())
  require node.kind == JInt and result > 0, "Expected positive integer count"

proc canonical*(node: JsonNode): string =
  var items: Strings = @[]
  case node.kind
  of JObject:
    for k, v in node.pairs: items.add escapeJson(k) & ":" & canonical(v)
    items.sort()
    result = "{" & items.join(",") & "}"
  of JArray:
    for v in node.items: items.add canonical(v)
    result = arrayText(items)
  of JBool: result = $node.getBool()
  of JInt: result = $node.getInt()
  of JString: result = escapeJson(node.getStr())
  of JFloat: result = $node.getFloat()
  of JNull: result = "null"
