# id: missingExplicitReader
# mode: check
# category: nimony
# expect: Type mismatch
import sersir, packed
from settings import Unimplemented
var r = reader(@[])
discard decode(r, Unimplemented)
