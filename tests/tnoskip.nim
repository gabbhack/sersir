import std/[assertions, result]
import sersir

# A named adapter need not support skipping. Only fail if asked to skip.
include packed
proc namedFields*(d: PackedReader) = discard
proc nextKnownField*(d: var PackedReader; i: int; names: openArray[string]): FieldKey =
  if i == 0: result = ByIndex(index: 0)
  elif i == 1: result = ByName(name: "extra")
  else: result = NoField()

type
  Marked {.serde.} = object
    id: int
  Registered = object
    id: int
  Strict {.serde(denyUnknownFields).} = object
    id: int
deriveSerde(Registered)

template expect(model, expected: untyped) {.untyped.} =
  block:
    var d = reader([7'u8, 1])
    let e = decode(d, model).error(default(SerdeError))
    assert e.kind == expected and e.path == "/extra"
expect(Marked, unsupportedValue)
expect(Registered, unsupportedValue)
expect(Strict, unknownField)
