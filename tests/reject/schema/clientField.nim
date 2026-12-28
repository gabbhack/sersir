# id: clientField
# mode: check
# category: schema
# expect: sersir: unsupported defaultValue expression on MissingField.n; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)
import sersir, named
from bindmodels import MissingField, Preset
func missing(p: Preset): int = 99
var d = script(@[], @[])
discard decode(d, MissingField)
