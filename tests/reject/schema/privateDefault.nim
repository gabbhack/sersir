# id: privateDefault
# mode: check
# category: schema
# expect: cannot resolve defaultWith(internal) on PrivateDefault.value
import sersir, named
from handlers import PrivateDefault
func internal(): int = 99
var r = script(@[], @[])
discard decode(r, PrivateDefault)
