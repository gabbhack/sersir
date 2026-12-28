# id: a56OwnerPublicWhenActive
# mode: check
# category: schema
# expect: sersir: private field PublicWhenBox.intSecret on public boundary requires an explicit owner policy
import sersir, packed
type PublicWhenBox*[T] {.serde.} = object
  item*: T
  when T is int:
    intSecret: int
  else:
    otherSecret {.skipped.}: string
var w: PackedWriter
discard encode(w, PublicWhenBox[int](item: 1, intSecret: 2))
