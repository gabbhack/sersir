# id: collision
# mode: check
# category: schema
# expect: sersir: duplicate read name: nick (first field: User.name; conflicting field: User.nick)
import sersir, packed
type User {.serde.} = object
  name {.aliases("nick").}: string
  nick: string
var input = reader(@[])
discard decode(input, User)
