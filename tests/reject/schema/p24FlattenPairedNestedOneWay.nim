# id: p24FlattenPairedNestedOneWay
# mode: check
# category: schema
# expect: sersir: paired schema Parent cannot structurally include read-only model OneWay at Parent.child.sub
import sersir, named
type
  OneWay {.deserialize.} = object
    v: int
  Child {.serde(flattenable).} = object
    sub: OneWay
  Parent {.deserialize.} = object
    child {.flatten.}: Child
var r = script(@[], @[])
discard decode(r, Parent)
