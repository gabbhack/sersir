import checkcalls
import std/assertions
import sersir

# A named adapter need not support skipping. Only fail if asked to skip.
include packed
proc namedFields*(d: PackedReader) = discard
proc nextKnownField*(d: var PackedReader; i: RecordPosition; names: openArray[string]): KnownKey =
  if int(i) == 0: result = KnownHit(spelling: SpellingId(0))
  elif int(i) == 1: result = KnownUnknown(name: "extra")
  else: result = KnownEnd()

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
    let e = rejected(decode(d, model))
    assert e.kind == expected and e.path == "/extra"
expect(Marked, unsupportedValue)
expect(Registered, unsupportedValue)
expect(Strict, unknownField)
