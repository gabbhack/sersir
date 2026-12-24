import sersir/plugin/indices
type Row = object
  name: string
proc `=copy`(d: var Row; s: Row) {.error.}
proc `=dup`(s: Row): Row {.error.}
var xs = default(Pool[FieldId, Row])
let id = xs.nextId
xs.add Row(name: "x")
xs[id].name.add "y"
for i, r in xs:
  if i != id or r.name != "xy": panic "bad row"
when defined(fail): discard xs[RootRecord]

import sersir/protocol
when defined(badSpelling):
  discard KnownHit(spelling: RecordPosition(0))
when defined(badPair):
  let pos: PairPosition = ElementPosition(0)
  discard pos
when defined(badField):
  discard ByIndex(index: SpellingId(0))
