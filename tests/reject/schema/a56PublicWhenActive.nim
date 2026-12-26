# id: a56PublicWhenActive
# mode: check
# category: schema
# expect: sersir: private field PublicWhenBox.intSecret on public boundary requires an explicit owner policy
import sersir, packed
import privacybridge
var r = reader(@[1'u8, 2])
discard decode(r, PublicWhenBox[int])
