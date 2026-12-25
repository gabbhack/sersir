# id: s20OmitNoneTransparent
# mode: check
# category: schema
# expect: sersir: transparent has no field keys; remove flatten, renaming, aliases, omitNone or skipSerializeIf on Wrap.age
import sersir, named, std/opt
type Wrap {.serde(transparent).} = object
  age {.omitNone.}: Opt[int]
var r = script(@[], @[])
discard decode(r, Wrap)
