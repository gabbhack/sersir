## Same overloads and results on both sides of the module boundary (#3).
import sersir, named, std/[assertions, opt]
from defaultfunc import Flags, Base
from defaulttemplate import Options

var empty = script(@[], @[])
try:
  let m = decode(empty, Flags)
  assert not m.implicit and m.explicit and not m.builtin and m.factory
  assert not m.discarded and not m.ignored
except SerdeFailure as failure: panic diagnostic(failure).message
try:
  let m = decode(empty, Options)
  assert not m.implicit and m.explicit and not m.builtin and m.factory and m.bare == 6
  assert m.add == 3 and m.multiply == 2 and m.subtract == 77 and m.divide == 12
  assert m.picked.get(0) == 1 and m.positional.get(0) == 1
except SerdeFailure as failure: panic diagnostic(failure).message

type Child = object of Base[bool]
  own {.defaultValue.}: bool

deriveDeserialize(Child)
try:
  let m = decode(empty, Child)
  assert not m.inherited and not m.specialized and not m.own
except SerdeFailure as failure: panic diagnostic(failure).message

# A client overload must not participate, even through the argument type.
type External = distinct int
func default*(t: typedesc[External]): External = External(5)
proc deserialize*[D: Deserializer](r: var D; t: typedesc[External]): External {.raises: SerdeFailure.} =
  External(deserialize(r, int))
var genericInput = script(@[], @[])
try:
  let x = decode(genericInput, Base[External])
  assert int(x.inherited) == 0 and int(x.specialized) == 0
except SerdeFailure as failure: panic diagnostic(failure).message
