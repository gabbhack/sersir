# id: genericForward
# mode: check
# category: schema
# expect: deserialize cycle
import sersir, packed
type
  Loop {.serde(transparent).} = ref object
    item: Box[Loop]
  Base[T] = object of RootObj
    when T is int: number: int
    else: value: T
  Box[T] {.serde(transparent).} = object of Base[T]
var d = reader([])
discard decode(d, Loop)
