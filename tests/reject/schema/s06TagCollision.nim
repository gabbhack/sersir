# id: s06TagCollision
# mode: check
# category: schema
# expect: sersir: internal tag conflicts with field Item.value: type [s06TagCollision.nim(6, 6) vs s06TagCollision.nim(9, 5)]
import sersir, named
type Item {.serde(tag("type")).} = object
  case
  of A:
    value {.aliases("type").}: int
var r = script(@[], @[])
discard decode(r, Item)
