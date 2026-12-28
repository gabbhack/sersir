# id: a57EnvelopeDirect
# mode: check
# category: schema
# expect: sersir: private field Hidden.cache on public boundary (reached via EnvelopeBadDirect.h)
import sersir, packed
import privacybridge
runLocalHidden()
var r = reader(@[1'u8, 1, 97])
discard decode(r, EnvelopeBadDirect)
