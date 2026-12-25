# id: s06DirectionalWriteDup
# mode: check
# category: schema
# expect: sersir: duplicate write name: x (first field: Out.a; conflicting field: Out.b) [s06DirectionalWriteDup.nim(7, 3) vs s06DirectionalWriteDup.nim(8, 3)]
import sersir, named
type Out {.serialize.} = object
  a {.renameSerialize("x").}: int
  b {.renameSerialize("x").}: int
var w: KeyWriter
discard encode(w, Out(a: 1, b: 2))
