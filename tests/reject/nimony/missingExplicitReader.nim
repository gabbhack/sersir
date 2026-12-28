# id: missingExplicitReader
# mode: check
# category: nimony
# expect: deserialize(ssReader, int64, MissingCodec)
import sersir, packed
from settings import Unimplemented
var r = reader(@[])
discard decode(r, Unimplemented)
