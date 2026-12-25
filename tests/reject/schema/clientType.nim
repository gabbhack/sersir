# id: clientType
# mode: check
# category: schema
# expect: sersir: cannot resolve defaultWith(PrivateArg) on HiddenType.n
import sersir, named
from bindmodels import HiddenType
type PrivateArg = object
var d = script(@[], @[])
discard decode(d, HiddenType)
