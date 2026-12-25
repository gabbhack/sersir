# id: foreignUnmarkedBox
# mode: check
# category: nimony
# expect: Type mismatch
import sersir, packed
from privacyowner import UnmarkedBox
var w: PackedWriter
discard encode(w, UnmarkedBox[int](item: 1))
