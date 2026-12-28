# id: aliasRefPolicy
# mode: check
# category: nimony
# expect: ref Data not nil does not match constraint T
import sersir, packed
type
  Data* {.serde.} = object
    id*: int
  RefAlias* {.serde(renameAll(SnakeCase)).} = ref Data
var w: PackedWriter
discard encode(w, RefAlias(id: 1))
