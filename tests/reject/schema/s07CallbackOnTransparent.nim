# id: s07CallbackOnTransparent
# mode: check
# category: schema
# expect: transparent has no keys; remove record naming and unknown-key options on Wrap
import sersir, named
proc cb(key: string) = discard
type Wrap {.serde(transparent, onUnknownKeys(cb)).} = object
  id: int
var r = script(@[], @[])
discard decode(r, Wrap)
