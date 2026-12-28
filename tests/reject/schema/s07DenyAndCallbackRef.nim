# id: s07DenyAndCallbackRef
# mode: check
# category: schema
# expect: denyUnknownFields cannot be combined with onUnknownKeys
import sersir, named
proc cb(key: string) = discard
type Node {.serde(denyUnknownFields, onUnknownKeys(cb)).} = ref object
  id: int
var r = script(@[], @[])
discard decode(r, Node)
