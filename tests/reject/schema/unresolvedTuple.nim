# id: unresolvedTuple
# mode: check
# category: schema
# expect: sersir: unsupported defaultValue expression on Unresolved.pair; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)
import sersir, named
from bindmodels import Unresolved
type ClientOnly = int
var r = script(@[], @[])
discard decode(r, Unresolved)
