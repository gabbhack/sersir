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
  SpellingId* = distinct int
  Index* = FieldId | RecordId | LayoutId | GateId | ChoiceId | SlotId | GroupId | GroupOffset | SpellingId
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
func `[]`*[I: Index; T](p: Pool[I, T]; id: I): var T {.inline, requires: int(id) >= 0 and int(id) < p.data.len.} =
  p.data[int(id)]
iterator items*[I: Index; T](p: Pool[I, T]): var T =
  for item in p.data: yield item
iterator pairs*[I: Index; T](p: Pool[I, T]): (I, var T) =
  for i, item in p.data: yield (I(i), item)
func join*[I: Index](p: Pool[I, string]; sep: string): string = p.data.join(sep)
func `[]=`*[I: Index; T](p: var Pool[I, T]; id: I; value: sink T) {.inline, requires: int(id) >= 0 and int(id) < p.data.len.} =
  p.data[int(id)] = ensureMove(value)
