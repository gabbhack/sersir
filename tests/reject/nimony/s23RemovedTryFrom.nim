# id: s23RemovedTryFrom
# mode: check
# category: nimony
# expect: expected pragma
import sersir, packed
proc f(x: int): int {.raises: SerdeFailure.} = x
type Row {.deserialize.} = object
  n {.tryFrom(int, f).}: int
var r = reader([])
discard decode(r, Row)
