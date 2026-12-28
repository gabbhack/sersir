# id: p24FlattenPairedRenameSer
# mode: check
# category: schema
# expect: sersir: renameSerialize is not allowed in paired schema
import sersir, named
type
  Child {.serde(flattenable).} = object
    n {.renameSerialize("x").}: int
  Parent {.serialize.} = object
    child {.flatten.}: Child
var w: KeyWriter
discard encode(w, Parent(child: Child(n: 1)))
