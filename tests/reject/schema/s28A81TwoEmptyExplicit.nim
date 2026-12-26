# id: s28A81TwoEmptyExplicit
# mode: check
# category: schema
# expect: sersir: untagged has multiple empty branches
import sersir, named
type
  K = enum kA, kB, kC
  Bad {.serde.} = object
    case kind {.untagged.}: K
    of kA: discard
    of kB: discard
    of kC: x: int
var r = script(@[], @[])
discard decode(r, Bad)
