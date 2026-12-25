# id: ambiguousWithCodec
# mode: check
# category: nimony
# expect: ambiguous call
import sersir, packed
type LocalTag = object
proc serialize[S: Serializer](s: var S; v: int; c: typedesc[LocalTag]) {.raises: SerdeFailure.} = serialize(s, v + 1)
proc serialize[S: Serializer](s: var S; v: int; c: typedesc[LocalTag]) {.raises: SerdeFailure.} = serialize(s, v + 2)
type Row {.serialize.} = object
  n {.with(LocalTag).}: int
var w: PackedWriter
discard encode(w, Row(n: 5))
