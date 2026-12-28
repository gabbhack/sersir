# id: specializedAlias
# mode: check
# category: nimony
# expect: Payload[int64] does not match constraint T
import sersir, packed
type
  Payload[T] = object
    x: T
  Link[T] {.serde(transparent).} = Payload[T]
var w: PackedWriter
discard encode(w, Link[int](x: 1))
