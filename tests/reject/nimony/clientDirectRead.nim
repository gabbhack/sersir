# id: clientDirectRead
# mode: check
# category: nimony
# expect: undeclared field: 'secret' for type WithIncluded
import privacybridge
let m = makeIncluded()
discard m.secret
