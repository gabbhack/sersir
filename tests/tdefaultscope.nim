## Same overloads and results on both sides of the module boundary (#3).
import sersir, named, std/[assertions, opt]
from defaultfunc import Flags, Base
from defaulttemplate import Options

var empty = script(@[], @[])
case decode(empty, Flags)
of Ok(m):
  assert m.implicit and m.explicit and not m.builtin and m.factory
  assert m.discarded and m.ignored
of Err(e): assert false, e.message
case decode(empty, Options)
of Ok(m):
  assert m.implicit and m.explicit and not m.builtin and m.factory and m.bare == 6
  assert m.add == 3 and m.multiply == 2 and m.subtract == 77 and m.divide == 12
  assert m.picked.get(0) == 1 and m.positional.get(0) == 1
of Err(e): assert false, e.message

type Child = object of Base[bool]
  own {.defaultValue.}: bool

deriveDeserialize(Child)
case decode(empty, Child)
of Ok(m): assert m.inherited and m.specialized and not m.own
of Err(e): assert false, e.message

# A client overload must not participate, even through the argument type.
type External = distinct int
func default*(t: typedesc[External]): External = External(5)
proc deserialize*[D: Deserializer](r: var D; t: typedesc[External]): External {.raises: SerdeFailure.} =
  External(deserialize(r, int))
var genericInput = script(@[], @[])
case decode(genericInput, Base[External])
of Ok(x): assert int(x.inherited) == 0 and int(x.specialized) == 0
of Err(e): assert false, e.message
