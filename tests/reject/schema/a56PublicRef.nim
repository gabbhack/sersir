# id: a56PublicRef
# mode: check
# category: schema
# expect: sersir: private field PublicRefBad.secret on public boundary requires an explicit owner policy
import sersir, packed
import privacybridge
var r = reader(@[1'u8, 2])
discard decode(r, PublicRefBad)
