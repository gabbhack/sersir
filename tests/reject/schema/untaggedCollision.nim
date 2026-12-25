# id: untaggedCollision
# mode: check
# category: schema
# expect: sersir: duplicate read name
import sersir, named
type Item {.serde(untagged).} = object
  case
  of A: i {.aliases("j").}: int
  of B: j: string
var input = script(@[], @[])
discard decode(input, Item)
