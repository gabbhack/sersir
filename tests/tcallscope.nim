## Only the argument type and the client overloads are visible here.
import checkcalls
import sersir, named, packed, std/[assertions, opt]
from callowner import Converted, Calls, ReadHooks, WriteHooks, deserialize
from rankowner import Ranked, direct, directNamed, Shared

type Id = distinct int
func pick*(v: Id): int = 98
func pick*[T](v: Id): int = 99
template default(t: typedesc[bool]): bool = true
proc take*[T](r: var Named): int = 99

var empty = script(@[], @[])
try:
  let m = decode(empty, Converted)
  assert int(m.direct) == 12 and int(m.qualified) == 13 and m.alias == 14
  assert not m.nested.flag and not m.scalar
except SerdeFailure as failure: panic diagnostic(failure).message
try:
  let m = decode(empty, Calls[Id])
  assert m.plain == 42 and m.grouped == 42 and m.named == 42
  assert m.applied == 42 and m.qualified == 42 and m.whole == 42
except SerdeFailure as failure: panic diagnostic(failure).message
try:
  let m = decode(empty, Ranked)
  assert m.zero.get(0) == 33 and m.one == 62 and m.option.get(0) == 99
  assert m.constrained == 89 and m.optional == 88
  assert m.independent == direct() and m.independent == 78 and m.expanded == 79
  assert m.three == 80 and m.four == 81
  assert m.named == directNamed() and m.named == 1 and m.specialized == 1
except SerdeFailure as failure: panic diagnostic(failure).message

try:
  let m = decode(empty, Shared)
  assert m.positional == 76 and m.named == 76
except SerdeFailure as failure: panic diagnostic(failure).message

var input = script(@["n"], @[3])
let row = must(decode(input, ReadHooks[int]))
assert row.n == 5
template namedFields*(s: PackedWriter): bool = true
var writer: PackedWriter
assert must(encode(writer, WriteHooks[int](n: row.n))) == @[]
