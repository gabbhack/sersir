# id: privateHandler
# mode: check
# category: schema
# expect: cannot resolve with(SecretCodec) on Hidden.id
import sersir, packed
from handlers import Hidden
type SecretCodec = object
proc serialize[S: Serializer](s: var S; v: int; c: typedesc[SecretCodec]) = discard
var w: PackedWriter
discard encode(w, Hidden(id: 1))
