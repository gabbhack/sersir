# id: foreignUnmarkedBox
# mode: check
# category: nimony
# expect: UnmarkedBox[int64] does not match constraint T
import sersir, packed
from privacyowner import UnmarkedBox
var w: PackedWriter
discard encode(w, UnmarkedBox[int](item: 1))
