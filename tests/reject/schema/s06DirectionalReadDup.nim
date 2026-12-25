# id: s06DirectionalReadDup
# mode: check
# category: schema
# expect: sersir: duplicate read name: x (first field: Inp.a; conflicting field: Inp.b) [s06DirectionalReadDup.nim(7, 3) vs s06DirectionalReadDup.nim(8, 3)]
import sersir, named
type Inp {.deserialize.} = object
  a {.renameDeserialize("x").}: int
  b {.aliases("x").}: int
var r = script(@[], @[])
discard decode(r, Inp)
