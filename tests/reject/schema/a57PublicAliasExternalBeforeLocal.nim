# id: a57PublicAliasExternalBeforeLocal
# mode: check
# category: schema
# expect: sersir: private field Hidden.cache on public boundary requires an explicit owner policy
import sersir, packed
import privacybridge
var w: PackedWriter
discard encode(w, makePublicAliasOfHidden())
runLocalHidden()
