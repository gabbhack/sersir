# id: s23SelectiveReexpViaHidden
# mode: check
# category: schema
# expect: sersir: private field ReexpHidden.cache on public boundary (reached via BadSelectiveHidden) requires an explicit owner policy
import sersir, packed
from s23selowner import BadSelectiveHidden
var w: PackedWriter
discard encode(w, BadSelectiveHidden(n: 1))
