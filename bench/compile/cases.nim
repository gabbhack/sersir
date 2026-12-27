## Deterministic two-module projects and single-module scaling consumers.
import common

const
  Projects* = "plain tiny core marker imports json mp both test-json test-mp"
  Probes* = "tiny parser marker local split"
  Scales* = "bare16 bare64 unused16 unused64 flat1 flat4 flat16 flat32 flat64 wide16 wide64 wide128 wide256 " &
    "depth4 depth8 depth16 choices2 choices4 choices6 choices8 calls32 write16 read16 explicit16 batch16 " &
    "hooks16 aliases16 mp16 both16"
  Directions* = "wideread128 widewrite128 mixed64"

type Project* = object
  domain*, app*, transport*: string

func formats*(name: string): Strings =
  case name
  of "json": result = @["Json"]
  of "mp": result = @["MsgPack"]
  of "both", "local", "split": result = @["Json", "MsgPack"]
  else: result = @[]

func imports(name: string): string =
  result = "import std/syncio, sersir"
  for fmt in formats(name): result.add ", sersir_" & fmt.toLowerAscii()
  result.add "\n"

proc project*(name: string; exceptions = true; layouts = false; flattenable = true): Project {.raises.} =
  result = Project(domain: readFile(here() / "domain.nim"), app: "import std/syncio, domain\n")
  if layouts:
    let contactDecl = if flattenable: "  Contact* {.flattenable.} = object" else: "  Contact* = object"
    result.domain = result.domain.replace("  Customer* {.serde.} = object\n    id*: int",
        contactDecl).replace(
      "    address*: Address", "\n  Id* {.serde(transparent).} = object\n    value*: int\n" &
      "  Customer* {.serde.} = object\n    id*: Id\n    contact* {.flatten.}: Contact\n    address*: Address")
  if name in ["plain", "tiny", "parser", "core"]:
    result.domain = result.domain.replace("import sersir\n", "")
    while " {." in result.domain:
      let start = result.domain.find(" {.")
      if start < 0: break
      let stop = result.domain.find(".}", start)
      require stop >= 0, "Malformed domain pragma"
      result.domain = result.domain.substr(0, start - 1) & result.domain.substr(stop + 2)
  case name
  of "core": result.app.add "import sersir/core\n"
  of "tiny", "parser": result.app.add "template neverUsed() {.plugin: \"stub\".}\n"
  of "marker": result.app.add "import sersir\n"
  of "plain": discard
  else: result.app = imports(if name in ["json", "mp"]: name else: "both") & "import domain\n"
  result.app.add """let order = Order(id: 7, items: @[Item(sku: "sku", units: 2)])
let page = Page[Order](items: @[order], cursor: 9)
echo page.items.len
"""
  var calls = ""
  for fmt in formats(name):
    if exceptions:
      calls.add "try:\n  let wire = to" & fmt & "(page)\n  let p = from" & fmt & "(wire, Page[Order])\n" &
        "  echo wire.len, \":\", p.items[0].items[0].units\nexcept SerdeFailure as e: echo diagnostic(e).message\n"
    else:
      calls.add "case to" & fmt & "(page)\nof Ok(wire):\n  case from" & fmt & "(wire, Page[Order])\n" &
        "  of Ok(p): echo wire.len, \":\", p.items[0].items[0].units\n  of Err(e): echo e.message\nof Err(e): echo e.message\n"
  if name in ["local", "split"]:
    let wrapper = "proc exchange*(page: Page[Order]) =\n" & calls.strip().indent(2) & "\n"
    if name == "split":
      result.transport = imports("both") & "import domain\n" & wrapper
      result.app = result.app.replace(imports("both"), "import std/syncio, transport\n")
    else: result.app.add wrapper
    calls = "exchange(page)\n"
  result.app.add calls

proc scale*(name: string): tuple[header, model, app: string] {.raises.} =
  let pos = name.find({'0'..'9'})
  require pos > 0, "Invalid scale: " & name
  let kind = name.substr(0, pos - 1)
  let n = integer(name.substr(pos))
  let fmt = if kind in ["mp", "both"]: kind else: "json"
  let header = if kind == "bare": "import std/syncio\n" else: imports(fmt)
  var model =
    if kind == "hooks": "func nonNeg(x: int) {.raises: SerdeFailure.} =\n  if x < 0: reject(invalidValue, \"negative\")\n"
    elif kind == "explicit": "func omit(x: int): bool = x == 0\n"
    else: ""
  let wide = kind.startsWith("wide") or kind == "mixed"
  let count = if wide or kind in ["choices", "calls"]: 1 else: n
  let marker =
    if kind == "bare": ""
    elif kind == "explicit": " {.serialize.}"
    elif kind == "batch": " {.deserialize.}"
    else: " {.serde.}"
  var names: Strings = @[]
  for i in 0 ..< count:
    names.add "Row" & $i
    model.add "type " & names[i] & marker & " = object\n"
    if kind == "choices":
      for j in 0 ..< n:
        model.add "  case flag" & $j & ": bool\n  of true: v" & $j & ": int\n  else: discard\n"
    else:
      for j in 0 ..< (if wide: n else: 4):
        var typ = "int"
        if kind == "depth" and i > 0 and j == 0: typ = names[i - 1]
        if kind == "mixed": typ = ["int", "uint8", "bool", "string"][j mod 4]
        var opts = ""
        if kind == "aliases": opts = " {.aliases(\"old" & $j & "\").}"
        if kind == "hooks": opts = " {.defaultValue: 0, validate(nonNeg).}"
        if kind == "explicit": opts = " {.skipSerializeIf(omit).}"
        if kind == "batch": opts = " {.defaultValue: 0.}"
        model.add "  f" & $j & opts & ": " & typ & "\n"
  if kind == "depth": names = @[names[^1]]
  if kind == "calls":
    for i in 1 ..< n: names.add "Row0"
  let writing = kind notin ["read", "wideread", "choices", "mixed", "batch"]
  var code = header & model
  for i, row in names:
    if writing: code.add "var x" & $i & ": " & row & "\n"
    if kind in ["bare", "unused"]:
      code.add "discard x" & $i & "\n"
      continue
    for f in formats(fmt):
      if writing:
        code.add "try: discard to" & f & "(x" & $i & ")\nexcept SerdeFailure as e: panic diagnostic(e).message\n"
      if kind notin ["write", "widewrite", "explicit"]:
        let empty = if f == "Json": "\"{}\"" else: "[0x80'u8]"
        code.add "try: discard from" & f & "(" & empty & ", " & row & ")\nexcept SerdeFailure: discard\n"
  result = (header, model, code)
