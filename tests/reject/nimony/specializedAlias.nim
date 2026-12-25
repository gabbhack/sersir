# id: specializedAlias
# mode: check
# category: nimony
# expect: Type mismatch
import sersir, packed
type
  Payload[T] = object
    x: T
  Link[T] {.serde(transparent).} = Payload[T]
var w: PackedWriter
discard encode(w, Link[int](x: 1))
