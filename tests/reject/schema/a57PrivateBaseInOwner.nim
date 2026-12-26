# id: a57PrivateBaseInOwner
# mode: check
# category: schema
# expect: sersir: private field Base.cache on public boundary requires an explicit owner policy
import sersir, packed
type
  Base = object of RootObj
    cache: string
  PublicChild* {.serde(skipPrivate).} = object of Base
    id*: int
var w: PackedWriter
discard encode(w, PublicChild(cache: "x", id: 1))
