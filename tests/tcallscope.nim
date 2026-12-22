## Only the argument type and the client overloads are visible here.
import sersir, named, packed, std/[assertions, result, opt]
from callowner import Converted, Calls, Hooks, deserialize
from rankowner import Ranked, direct, directNamed, Shared

type Id = distinct int
func pick*(v: Id): int = 98
func pick*[T](v: Id): int = 99
template default(t: typedesc[bool]): bool = true
proc take*[T](r: var Named): int = 99

var empty = script(@[], @[])
case decode(empty, Converted)
of Ok(m):
  assert int(m.direct) == 12 and int(m.qualified) == 13 and m.alias == 14
  assert not m.nested.flag and not m.scalar
of Err(e): assert false, e.message
case decode(empty, Calls[Id])
of Ok(m):
  assert m.plain == 42 and m.grouped == 42 and m.named == 42
  assert m.applied == 42 and m.qualified == 42 and m.whole == 42
of Err(e): assert false, e.message
case decode(empty, Ranked)
of Ok(m):
  assert m.zero.get(0) == 33 and m.one == 62 and m.option.get(0) == 99
  assert m.constrained == 89 and m.optional == 88
  assert m.independent == direct() and m.independent == 78 and m.expanded == 79
  assert m.three == 80 and m.four == 81
  assert m.named == directNamed() and m.named == 1 and m.specialized == 1
of Err(e): assert false, e.message

case decode(empty, Shared)
of Ok(m): assert m.positional == 76 and m.named == 76
of Err(e): assert false, e.message

var input = script(@["n"], @[3])
let row = decode(input, Hooks[int]).get(Hooks[int]())
assert row.n == 5
template namedFields*(s: PackedWriter): bool = true
var writer: PackedWriter
assert encode(writer, row).get(@[1'u8]) == @[]
