# id: privateQuoted
# mode: check
# category: schema
# expect: cannot resolve skipSerializeIf(omit) on PrivatePredicate.token
import sersir, named
from handlers import PrivatePredicate
func omit(token: string): bool = false
var w: KeyWriter
discard encode(w, PrivatePredicate(token: "demo"))
