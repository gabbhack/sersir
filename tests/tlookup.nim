import sersir, named, std/[assertions, result]
from settings import localSettings
from shadow import Entry, Other, check, local, serialize, deserialize

localSettings()
local()
var empty = script(@[], @[])
check(decode(empty, Entry).get(Entry()), decode(empty, Other).get(Other()))
var keys: KeyWriter
assert encode(keys, Other(visible: 1)).get(@[]) == @["visible"]

from mixedowner import Mixed, Registered, calls, deserialize
from std/opt import get

type Id = distinct int
func len*(v: Id): int = 98
func len*[T](v: Id): int = 99
func `+`*(x: Id; y: int): int = 97

case decode(empty, Mixed[Id])
of Ok(m):
  assert m.plain == 42 and m.grouped == 42 and m.applied == 42
  assert m.operator == 43 and m.qualified == 42 and m.value == 6
of Err(e): assert false, e.message

var present = script(@["lazy"], @[12])
let supplied = decode(present, Registered[Id]).get(Registered[Id]())
assert supplied.lazy == 12 and calls == 0
case decode(empty, Registered[Id])
of Ok(m):
  assert m.value == 42 and m.positional == 78 and m.named == 78
  assert m.nested.get(0) == 3 and m.selected.get(0) == 7
  assert m.lazy == 43 and calls == 1
of Err(e): assert false, e.message

# No operator is imported into the decoder's module.
from opvalues import Operators, RegisteredOps, deserialize
case decode(empty, Operators)
of Ok(m): assert m.infix == 78 and m.quoted == 78 and m.prefix == 49
of Err(e): assert false, e.message
case decode(empty, RegisteredOps)
of Ok(m): assert m.product == 78
of Err(e): assert false, e.message
