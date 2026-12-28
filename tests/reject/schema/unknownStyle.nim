# id: unknownStyle
# mode: check
# category: schema
# expect: sersir: unknown name style
import sersir, packed
type Item {.serde(renameAll(NotAStyle)).} = object
  id: int
var writer: PackedWriter
discard encode(writer, Item(id: 1))
