## Distinct domains for the schema graph. Only iteration and storage know
## physical offsets. Never convert between unrelated IDs via an integer.
{.feature: "staticContracts".}
import std/strutils

type
  FieldId* = distinct int
  RecordId* = distinct int
  LayoutId* = distinct int
  GateId* = distinct int
  ChoiceId* = distinct int
  SlotId* = distinct int
  GroupId* = distinct int
  GroupOffset* = distinct int
  QueryId* = distinct int
  ReceiverId* = distinct int
  Index* = QueryId | ReceiverId | FieldId | RecordId | LayoutId | GateId | ChoiceId | SlotId | GroupId | GroupOffset
  Pool*[I: Index; T] = object
    data: seq[T]

const
  RootRecord* = RecordId(0)
  RootLayout* = LayoutId(0)
  Shared* = GateId(0)

func `==`*[I: Index](a, b: I): bool {.inline.} = int(a) == int(b)
func `$`*[I: Index](id: I): string {.inline.} = $int(id)
func len*[I: Index; T](p: Pool[I, T]): int {.inline.} = p.data.len
func nextId*[I: Index; T](p: Pool[I, T]): I {.inline.} = I(p.len)
func add*[I: Index; T](p: var Pool[I, T]; value: sink T) {.inline.} =
  p.data.add ensureMove(value)
# IDs have a domain but cannot encode a particular pool's dynamic length.
# Check that boundary once, even in a release build of the compiler plugin.
proc offset[I: Index](id: I; count: int): int {.inline, ensures: result >= 0 and result < count.} =
  let i = int(id)
  if i < 0 or i >= count: panic "invalid schema index"
  result = i
proc `[]`*[I: Index; T](p: Pool[I, T]; id: I): var T {.inline.} =
  p.data[offset(id, p.data.len)]
iterator items*[I: Index; T](p: Pool[I, T]): var T =
  for item in p.data: yield item
iterator pairs*[I: Index; T](p: Pool[I, T]): (I, var T) =
  for i, item in p.data: yield (I(i), item)
func join*[I: Index](p: Pool[I, string]; sep: string): string = p.data.join(sep)
proc `[]=`*[I: Index; T](p: var Pool[I, T]; id: I; value: sink T) {.inline.} =
  let i = int(id)
  if i < 0 or i >= p.data.len: panic "invalid schema assignment"
  p.data[i] = ensureMove(value)
