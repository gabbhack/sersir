# id: skipReadRefDefault
# mode: check
# category: schema
# expect: sersir: cannot implicitly default non-nil reference Row.user
import sersir, named
type
  User = ref object
    id: int
  Row {.deserialize.} = object
    user {.skipDeserializing.}: User
var r = script(@[], @[])
discard decode(r, Row)
