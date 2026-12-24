## Appending a freshly decoded item must not copy it or dispatch on the model.
import sersir, packed, checkcalls, std/assertions

type Ticket = object
  id: int

var released: int
proc `=copy`(dest: var Ticket; src: Ticket) {.error.}
proc `=dup`(src: Ticket): Ticket {.error.}
func `=wasMoved`(x: var Ticket) {.nodestroy, inline.} = x.id = 0
proc `=destroy`(x: Ticket) {.sideEffect.} =
  if x.id != 0: inc released

proc append*(s: var seq[Ticket]; elem: sink Ticket) = panic "model append"
proc add*(s: var seq[Ticket]; elem: sink Ticket) = panic "model add"
proc add*[T](s: var seq[Ticket]; elem: sink Ticket) = panic "generic model add"
proc deserialize*[D: Deserializer](d: var D; t: typedesc[Ticket]): Ticket {.raises: SerdeFailure.} =
  result = Ticket(id: int(d.readInt()))

proc readOk() =
  var d = reader([5'u8, 1, 2, 3, 4, 5])
  let tickets = must(decode(d, seq[Ticket]))
  assert tickets.len == 5
  for i in 0 ..< tickets.len:
    assert tickets[i].id == i + 1
  assert released == 0

proc nested() =
  var d = reader([2'u8, 2, 1, 2, 1, 3])
  let tickets = must(decode(d, seq[seq[Ticket]]))
  assert tickets.len == 2 and tickets[0][1].id == 2 and tickets[1][0].id == 3

readOk()
assert released == 5
var d = reader([3'u8, 6, 7])
let e = rejected(decode(d, seq[Ticket]))
assert e.kind == invalidSyntax and e.path == "/2"
assert released == 7
nested()
assert released == 10
{.feature: "assumeSync".}
