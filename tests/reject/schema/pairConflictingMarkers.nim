# id: pairConflictingMarkers
# mode: check
# category: schema
# expect: sersir: conflicting mode marker deserialize on Row
import sersir, named
type Row {.serialize(deserialize).} = object
  n: int
var w: KeyWriter
discard encode(w, Row(n: 1))
