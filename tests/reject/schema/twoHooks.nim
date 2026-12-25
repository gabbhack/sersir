# id: twoHooks
# mode: check
# category: schema
# expect: sersir: conflicting node strategies: with cannot be combined with via on User.name
import sersir, packed
type Full = object
type User {.serde.} = object
  name {.with(Full), via(string).}: string
var input = reader(@[])
discard decode(input, User)
