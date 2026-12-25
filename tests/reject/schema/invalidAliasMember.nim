# id: invalidAliasMember
# mode: check
# category: schema
# expect: sersir: unsupported defaultValue expression on Item.kind; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)
import sersir, named
type
  Mode = enum easy, hard
  Alias = Mode
func bogus(t: typedesc[Alias]): Mode = hard
type Item {.serde.} = object
  kind {.defaultValue: Alias.bogus.}: Alias
var r = script(@[], @[])
discard decode(r, Item)
