# id: mutualWriters
# mode: check
# category: schema
# expect: serialize cycle
import sersir, packed
type
  A {.serialize(transparent).} = ref object
    b: B
  B {.serialize(transparent).} = ref object
    back: A
    value {.skipSerializing.}: int
proc write(x: A) {.raises: SerdeFailure.} =
  var w = default(PackedWriter)
  discard encode(w, x)
