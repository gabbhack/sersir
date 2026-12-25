import sersir, named, packed, checkcalls, std/assertions

func zero(n: int): bool = n == 0

type
  Internal[T] {.serde(tag("type"), renameAll(CamelCase)).} = object
    id: int
    case
    of Circle:
      radius {.aliases("r").}: T
      extra {.defaultValue: 0.}: int
    of Stop: discard
  InternalOut[T] {.serialize(tag("type"), renameAll(CamelCase)).} = object
    id: int
    case
    of CircleOut:
      radius: T
      extra {.skipSerializeIf(zero).}: int
    of StopOut: discard
  Adjacent {.serdeOptions(tag("k"), content("a/b~"), denyUnknownFields).} = object
    case
    of Text: text: string
    of Done: discard
  Size = object
    height {.aliases("h").}: int
  Bare {.serde(untagged).} = object
    id: int
    case
    of Wide: width: int
    of Tall: size {.flatten.}: Size
    of Empty: discard
    tail: int

deriveSerde(Adjacent)

var first = script(@["type", "r", "id"], @[10, 4], @["circle"])
let circle = must(decode(first, Internal[int]))
case circle
of Circle(r, x): assert r == 10 and x == 0 and circle.id == 4
else: assert false
var a, b, c, e: KeyWriter
assert must(encode(a, InternalOut[int].CircleOut(id: circle.id, radius: 10, extra: 0))) == @["type", "id", "radius"]
assert must(encode(b, Internal[int].Stop(id: 5))) == @["type", "id"]

var data = script(@["k", "a/b~", "text"], @[], @["Text", "ok"])
let text = must(decode(data, Adjacent))
case text
of Text(s): assert s == "ok"
else: assert false
assert must(encode(c, text)) == @["k", "a/b~", "text"]
assert must(encode(e, Adjacent.Done())) == @["k", "a/b~"]

var inferred = script(@["tail", "h", "id"], @[5, 6, 4])
let tall = must(decode(inferred, Bare))
case tall
of Tall(size): assert size.height == 6 and tall.id == 4 and tall.tail == 5
else: assert false
var d: KeyWriter
assert must(encode(d, tall)) == @["id", "height", "tail"]
var fallback = script(@["id", "tail"], @[4, 5])
case must(decode(fallback, Bare))
of Empty(): discard
else: assert false

template fails(model, input, failure, pointer: untyped) {.untyped.} =
  block:
    var source = input
    let err = rejected(decode(source, model))
    assert err.kind == failure and err.path == pointer

fails(Internal[int], script(@[], @[]), missingField, "/type")
fails(Internal[int], script(@["radius"], @[]), invalidValue, "/radius")
fails(Internal[int], script(@["type"], @[]), wrongType, "/type")
fails(Internal[int], script(@["type"], @[], @["Circle"]), invalidValue, "/type")
fails(Internal[int], script(@["type", "type"], @[], @["stop"]), duplicateField, "/type")
fails(Internal[int], script(@["type", "r", "radius"], @[9], @["circle"]), duplicateField, "/radius")
fails(Adjacent, script(@["k"], @[], @["Done"]), missingField, "/a~1b~0")
fails(Adjacent, script(@["k", "k"], @[], @["Text"]), duplicateField, "/k")
fails(Adjacent, script(@["k", "other"], @[], @["Text"]), unknownField, "/other")
fails(Adjacent, script(@["k", "a/b~"], @[], @["Text"]), missingField, "/a~1b~0/text")
fails(Adjacent, script(@["k", "a/b~", "extra"], @[], @["Done"]), unknownField, "/a~1b~0/extra")
fails(Bare, script(@["width", "h"], @[1, 2]), invalidValue, "")
fails(Bare, reader([]), unsupportedValue, "")
fails(Adjacent, reader([]), unsupportedValue, "")
fails(Internal[int], reader([]), unsupportedValue, "")
var positional: PackedWriter
assert rejected(encode(positional, tall)).kind == unsupportedValue
assert rejected(encode(positional, text)).kind == unsupportedValue
assert rejected(encode(positional, circle)).kind == unsupportedValue
