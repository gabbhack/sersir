# id: missingExplicitWriter
# mode: check
# category: nimony
# expect: Type mismatch
import sersir, packed
from settings import Unimplemented
var w: PackedWriter
discard encode(w, Unimplemented(n: 2))
