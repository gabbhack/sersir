# id: clientIndex
# mode: check
# category: schema
# expect: sersir: unsupported defaultValue expression on Indexed.n; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)
import sersir, named
from bindmodels import Indexed, Preset
func `[]`(p: Preset; i: int): int = 99
var d = script(@[], @[])
discard decode(d, Indexed)
