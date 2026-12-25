# id: privateHandler
# mode: check
# category: schema
# expect: cannot resolve serializeWith(secret) on Hidden.id
import sersir, packed
from handlers import Hidden
proc secret[S: Serializer](v: int; s: var S) = discard
var w: PackedWriter
discard encode(w, Hidden(id: 1))
