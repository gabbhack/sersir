from sersir import serialize

template serde() {.pragma.}
template renamed(name: untyped) {.pragma.}
template renameAll(style: untyped) {.pragma.}
type
  ForeignMarker* {.serde.} = object
    value*: int
  ForeignAlias* {.serde.} = ForeignMarker
  ForeignField* {.serialize.} = object
    value* {.renamed("not-a-sersir-name").}: int
  ForeignFieldAlias* {.renameAll(SnakeCase).} = ForeignField
