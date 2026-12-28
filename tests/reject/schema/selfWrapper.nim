# id: selfWrapper
# mode: check
# category: schema
# expect: transparent cannot forward to itself
import sersir, packed
type Loop {.serde(transparent).} = ref object
  next: Loop
var d = reader([])
discard decode(d, Loop)
