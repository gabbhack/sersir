# id: s21A82FlattenableMisplacedOnField
# mode: check
# category: schema
# expect: sersir: misplaced pragma flattenable
import sersir, named
type Host {.serde.} = object
  a {.flattenable.}: int
var r = script(@[], @[])
discard decode(r, Host)
