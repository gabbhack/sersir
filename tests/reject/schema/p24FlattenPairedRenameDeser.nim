# id: p24FlattenPairedRenameDeser
# mode: check
# category: schema
# expect: sersir: renameDeserialize is not allowed in paired schema
import sersir, named
type
  Child {.serde(flattenable).} = object
    n {.renameDeserialize("x").}: int
  Parent {.deserialize.} = object
    child {.flatten.}: Child
var r = script(@["x"], @[1])
discard decode(r, Parent)
