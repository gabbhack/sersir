# id: inheritedWriter
# mode: check
# category: schema
# expect: serialize cycle
import sersir, packed
type
  Base = ref object of RootObj
  Chain[T] {.serialize(transparent).} = ref object of Base
    child: Chain[T]
proc write(x: Chain[int]) {.raises: SerdeFailure.} =
  var w = default(PackedWriter)
  discard encode(w, x)
