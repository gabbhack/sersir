import checkcalls, std/assertions
import sersir, named, packed
from layoutowner import Envelope, toOut, valid, calls

type Id = distinct int
func preset*[N: static[int]](): int = 99
func omit*(x: int): bool = false
proc put*(v: int; w: var KeyWriter) = panic "wrong writer"
proc get*(r: var Named): int = panic "wrong reader"
proc default*(t: typedesc[int]): int = 99
proc default*[T: object](t: typedesc[T]): T = panic "unexpected default"

# Ordinary codecs and adapter extensions remain open.
proc deserialize*(d: var Named; t: typedesc[Id]): Id {.raises: SerdeFailure.} = Id(d.readInt() + 1)
proc serialize*(w: var KeyWriter; id: Id) = assert int(id) == 5
var data = script(@["token", "old", "number", "row-id"], @[4, 3, 4, 1])
let value = must(decode(data, Envelope[Id]))
assert value.valid(7)
var full: KeyWriter
assert must(encode(full, value.toOut)) == @["row-id", "user_id", "count", "local", "number", "token"]
var sparse = script(@["number", "user_id", "count", "row-id", "token"], @[4, 3, 0, 1, 4])
let omitted = must(decode(sparse, Envelope[Id]))
assert omitted.valid(0)
var short: KeyWriter
assert must(encode(short, omitted.toOut)) == @["row-id", "user_id", "local", "number", "token"]
assert calls == 2
var bad = script(@["old", "row-id", "user_id"], @[3, 1, 3])
let e = rejected(decode(bad, Envelope[Id]))
assert e.kind == duplicateField and e.path == "/user_id"
var unknown = script(@["nested"], @[42])
assert rejected(decode(unknown, Envelope[Id])).kind == unknownField
