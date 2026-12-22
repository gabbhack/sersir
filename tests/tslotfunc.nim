import checkcalls
import std/assertions
import sersir
from named import script
from slotmodels import Wide, WithDefaults

func default(t: typedesc[bool]): bool = true

var full = script(@["a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l", "m", "n", "o", "p"],
                  @[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16])
try:
  let row = decode(full, Wide)
  assert row.a == 1 and row.h == 8 and row.p == 16
except SerdeFailure as failure: panic diagnostic(failure).message

var partial = script(@["a"], @[1])
let missing = rejected(decode(partial, Wide))
assert missing.kind == missingField and missing.path == "/b"

var repeated = script(@["a", "a"], @[1, 2])
let duplicate = rejected(decode(repeated, Wide))
assert duplicate.kind == duplicateField and duplicate.path == "/a"

var empty = script(@[], @[])
try:
  let row = decode(empty, WithDefaults)
  assert row.a == 77 and row.p == 91
except SerdeFailure as failure: panic diagnostic(failure).message
