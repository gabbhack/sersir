# id: s23ModelWithRecordOption
# mode: check
# category: schema
# expect: sersir: whole-model with or via excludes record options on Row
import sersir, packed
type
  C = object
  Row {.serde(with(C), renameAll(SnakeCase)).} = object
    a: int
var w: PackedWriter
discard encode(w, Row(a: 1))
