# id: s07TwoArgCallbackOnRef
# mode: check
# category: nimony
# expect: too few arguments
import sersir, named
proc cb(model, key: string) = discard
type Node {.serde(onUnknownKeys(cb)).} = ref object
  id: int
var r = script(@[], @[])
discard decode(r, Node)
