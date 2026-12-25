# id: multipleParticipants
# mode: check
# category: schema
# expect: transparent requires exactly one field for serialize on Child; found 2
import sersir, packed
type
  Base = object of RootObj
    x: int
  Child {.serialize(transparent).} = object of Base
    y: int
var w: PackedWriter
discard encode(w, Child())
