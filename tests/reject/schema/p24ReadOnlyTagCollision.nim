# id: p24ReadOnlyTagCollision
# mode: check
# category: schema
# expect: sersir: internal tag conflicts with field
import sersir, named
type
  BadIn {.deserialize(tag("kind")).} = object
    case
    of Alpha:
      x {.renameDeserialize("kind").}: int
    of Beta:
      y: int
var r = script(@[], @[])
discard decode(r, BadIn)
