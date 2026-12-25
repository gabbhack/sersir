# id: aliasPolicyRename
# mode: check
# category: nimony
# expect: Type mismatch
import sersir, packed
type
  Data* = object
    userId*: int
  Alias* {.serde(renameAll(SnakeCase)).} = Data
var w: PackedWriter
discard encode(w, Alias(userId: 1))
