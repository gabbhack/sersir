## Owner module B for S10 (A72, A104): same-named factory `make` returning 19 (vs 5 in A and 99 in client).
import sersir
from s10ownera import BaseA

var makeBCalls* {.threadvar.}: int

proc make*(): int =
  system.inc makeBCalls
  result = 19

type
  DerivedB* {.serde.} = object of BaseA
    fromB* {.defaultWith(s10ownerb.make).}: int
    fromBPlain* {.defaultWith(make).}: int
