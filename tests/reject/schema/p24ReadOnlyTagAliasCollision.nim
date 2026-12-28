# id: p24ReadOnlyTagAliasCollision
# mode: check
# category: schema
# expect: sersir: internal tag conflicts with field
import sersir, named
type
  BadInAlias {.deserialize(tag("kind")).} = object
    case
    of Alpha:
      x {.aliases("kind").}: int
    of Beta:
      y: int
var r = script(@[], @[])
discard decode(r, BadInAlias)
