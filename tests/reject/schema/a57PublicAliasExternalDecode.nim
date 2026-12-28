# id: a57PublicAliasExternalDecode
# mode: check
# category: schema
# expect: sersir: private field Hidden.cache on public boundary requires an explicit owner policy
import sersir, packed
import privacybridge
runLocalHidden()
var r = reader(@[1'u8, 1, 97])
discard decode(r, PublicAliasOfHidden)
