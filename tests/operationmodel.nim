## The model and the test oracle do not import the client's overloads.
import sersir, named, std/assertions

func omit*(x: int): bool = x == 0

type
  Row* {.serde.} = object
    x* {.aliases("old"), defaultValue: 5.}: int
    y* {.defaultValue: 9, skipSerializeIf: omit.}: int
  Tagged* {.serde.} = object
    case kind*: bool
    of true: a*: int
    else: b*: int
    tail*: int
  Shape* {.serde.} = object
    case on* {.untagged.}: bool
    of true: a*, b*: int
    else: c*: int
  Sum* {.serde.} = object
    case
    of One: discard
    of Two: discard
  Mixed* {.serde.} = object
    first*: int8
    a*, b*, c*, d*, e*, f*, g*, h*, i*, j*, k*, l*, m*, n*, o*: int

proc same*(actual, expected: int) = assert actual == expected
proc same*(actual, expected: string) = assert actual == expected
proc same*(actual, expected: seq[byte]) = assert actual == expected
proc same*(actual, expected: seq[string]) = assert actual == expected
proc failure*[T](r: Result[T, SerdeError]; kind: ErrorKind; path: string) =
  case r
  of Ok(x): assert false, "expected rejection"
  of Err(e): assert e.kind == kind and e.path == path, e.message

proc lookup*(d: var Named; index: int; names: openArray[string]): FieldKey =
  case d.nextField(index, names.len)
  of NoField(): result = NoField()
  of ByName(key):
    if key == "negative": return ByIndex(index: -1)
    if key == "past": return ByIndex(index: names.len)
    if key == "second":
      assert index == 1
      return ByIndex(index: 2) # sorted spellings: old, x, y
    for i in 0 ..< names.len:
      if names[i] == key: return ByIndex(index: i)
    result = ByName(name: key)
  of ByIndex(i): panic "unexpected positional key"
