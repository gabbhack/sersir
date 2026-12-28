# id: specializedRefAlias
# mode: check
# category: nimony
# expect: ref Payload[int64] not nil does not match constraint T
import sersir, packed
type
  Payload[T] {.serde.} = object
    x: T
  Link[T] {.serde(transparent).} = ref Payload[T]
var w: PackedWriter
discard encode(w, Link[int](x: 1))
