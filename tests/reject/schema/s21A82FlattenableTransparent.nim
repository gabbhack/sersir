# id: s21A82FlattenableTransparent
# mode: check
# category: schema
# expect: sersir: flattenable conflicts with transparent
import sersir, named
type Bad {.serde(flattenable, transparent).} = object
  a: int
var r = script(@[], @[])
discard decode(r, Bad)
