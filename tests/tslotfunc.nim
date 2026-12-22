import std/[assertions, result]
import sersir
from named import script
from slotmodels import Wide, WithDefaults

func default(t: typedesc[bool]): bool = true

var full = script(@["a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l", "m", "n", "o", "p"],
                  @[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16])
case decode(full, Wide)
of Ok(row): assert row.a == 1 and row.h == 8 and row.p == 16
of Err(e): assert false, e.message

var partial = script(@["a"], @[1])
let missing = decode(partial, Wide).error(default(SerdeError))
assert missing.kind == missingField and missing.path == "/b"

var repeated = script(@["a", "a"], @[1, 2])
let duplicate = decode(repeated, Wide).error(default(SerdeError))
assert duplicate.kind == duplicateField and duplicate.path == "/a"

var empty = script(@[], @[])
case decode(empty, WithDefaults)
of Ok(row): assert row.a == 77 and row.p == 91
of Err(e): assert false, e.message
