## Secondary field-owner module for S04 A12 (s04other.make = 5).
import sersir

var otherMakeCalls* {.threadvar.}: int

proc make*(): int =
  inc otherMakeCalls
  result = 5

type
  OtherBase* {.serde.} = object of RootObj
    otherVal* {.defaultWith(s04other.make).}: int
