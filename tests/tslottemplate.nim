import std/[assertions, result]
import sersir
from named import script
from slotmodels import Wide, WithDefaults

template default(t: typedesc[bool]): bool = true

# Batch at 16 fields, group at 8 scalars of the same type.
type
  Narrow {.serde.} = object
    a, b, c, d, e, f, g, h, i, j, k, l, m, n, o: int
  Seven {.serde.} = object
    a, b, c, d, e, f, g: int
    h, i, j, k, l, m, n: uint8
    o, p: int16
  Eight = object
    a, b, c, d, e, f, g, h: int
    i, j, k, l, m, n, o: uint8
    p: int16

deriveSerde(Eight)

template expectMissing(model: untyped) {.untyped.} =
  block:
    var empty = script(@[], @[])
    let err = decode(empty, model).error(default(SerdeError))
    assert err.kind == missingField and err.path == "/a"

expectMissing(Narrow)
expectMissing(Seven)
expectMissing(Eight)
expectMissing(Wide)

var empty = script(@[], @[])
case decode(empty, WithDefaults)
of Ok(row): assert row.a == 77 and row.o == 77 and row.p == 91
of Err(e): assert false, e.message

var supplied = script(@["p", "a"], @[0, 1])
case decode(supplied, WithDefaults)
of Ok(row): assert row.a == 1 and row.b == 77 and row.p == 0
of Err(e): assert false, e.message
