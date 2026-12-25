# id: clientDirectCtor
# mode: check
# category: nimony
# expect: undeclared field: 'secret' for type WithIncluded
import privacybridge
discard WithIncluded(number: 7, secret: 5)
