# id: baseCollision
# mode: check
# category: schema
# expect: sersir: duplicate read name
import sersir, packed
type
  Base[T] {.serde.} = object of RootObj
    id {.aliases("old").}: T
  Child {.serde.} = object of Base[int]
    old: string
var input = reader(@[])
discard decode(input, Child)
