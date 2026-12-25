# id: inheritedReader
# mode: check
# category: schema
# expect: deserialize cycle
import sersir, packed
type
  Base = ref object of RootObj
  Chain {.serde(transparent).} = ref object of Base
    child: Chain
var d = reader([])
discard decode(d, Chain)
