# id: pairNestedReadOnlyBase
# mode: check
# category: schema
# expect: sersir: paired schema cannot inherit from read-only base Base
import sersir, packed
type
  Base {.deserialize.} = object of RootObj
    a: int
  Child {.serde.} = object of Base
    b: int
var r = reader([1'u8, 2])
discard decode(r, Child)
