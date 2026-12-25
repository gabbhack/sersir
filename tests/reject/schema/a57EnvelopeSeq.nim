# id: a57EnvelopeSeq
# mode: check
# category: schema
# expect: sersir: private field Hidden.cache on public boundary (reached via EnvelopeBadSeq.items)
import sersir, packed
import privacybridge
runLocalHidden()
var r = reader(@[0'u8])
discard decode(r, EnvelopeBadSeq)
