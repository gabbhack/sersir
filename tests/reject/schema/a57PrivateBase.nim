# id: a57PrivateBase
# mode: check
# category: schema
# expect: sersir: private field BareBaseNoPolicy.cache on public boundary requires an explicit owner policy
import sersir, packed
import privacybridge
var r = reader(@[1'u8, 97, 2])
discard decode(r, ChildOfBareBase)
