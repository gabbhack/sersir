# id: a72DefaultSumCtor
# mode: check
# category: schema
# expect: a72DefaultSumCtor.nim(11, 32) Error: sersir: unsupported defaultValue expression on Row.s; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)
import sersir, named
type State {.serde.} = object
  case
  of Wait: discard
  of Start: n: int
type Row {.serde.} = object
  s {.defaultValue: State.Start(n: 4).}: State
var r = script(@[], @[])
discard decode(r, Row)
