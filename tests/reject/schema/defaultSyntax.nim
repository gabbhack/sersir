# id: defaultSyntax
# mode: check
# category: schema
# expect: sersir: unsupported defaultValue expression on Row.n; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)
import sersir, named
type Row {.serde.} = object
  n {.defaultValue: (if true: 3 else: 4).}: int
var d = script(@[], @[])
discard decode(d, Row)
