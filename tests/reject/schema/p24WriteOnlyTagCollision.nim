# id: p24WriteOnlyTagCollision
# mode: check
# category: schema
# expect: sersir: internal tag conflicts with field
import sersir, named
type
  BadOut {.serialize(tag("kind")).} = object
    case
    of Alpha:
      x {.renameSerialize("kind").}: int
    of Beta:
      y: int
var w: KeyWriter
discard encode(w, BadOut.Alpha(x: 1))
