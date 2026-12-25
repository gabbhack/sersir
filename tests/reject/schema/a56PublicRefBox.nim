# id: a56PublicRefBox
# mode: check
# category: schema
# expect: sersir: private field PublicRefBoxBad.secret on public boundary requires an explicit owner policy
import sersir, packed
import privacybridge
var r = reader(@[1'u8, 2])
discard decode(r, PublicRefBoxBad[int])
