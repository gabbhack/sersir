# id: noParticipant
# mode: check
# category: schema
# expect: transparent requires exactly one field for deserialize on Empty; found 0
import sersir, packed
type Empty {.deserialize(transparent).} = object
  skipped {.skipDeserializing.}: int
var d = reader([])
discard decode(d, Empty)
