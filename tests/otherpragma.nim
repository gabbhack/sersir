template serde() {.pragma.}
template renamed(name: untyped) {.pragma.}
type
  ForeignMarker* {.serde.} = object
    value*: int
  ForeignField* = object
    value* {.renamed("not-a-sersir-name").}: int
