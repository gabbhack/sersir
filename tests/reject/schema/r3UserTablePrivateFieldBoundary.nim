# id: r3UserTablePrivateFieldBoundary
# mode: check
# category: schema
# expect: sersir: private field Table.secret on public boundary (reached via Envelope.data) requires an explicit owner policy
import sersir, packed
type
  Table[T] {.serde.} = object
    value*: T
    secret: int
  Envelope* {.serde.} = object
    data*: Table[int]
var w: PackedWriter
discard encode(w, Envelope(data: Table[int](value: 7, secret: 9)))
