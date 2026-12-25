# id: a57RepeatedGenericSpec
# mode: check
# category: schema
# expect: sersir: private field Hidden.cache on public boundary (reached via PublicBox.item)
import sersir, packed
type
  Hidden {.serde.} = object
    id*: int
    cache: string
  LocalBox[T] {.serde.} = object
    item*: T
  PublicBox*[T] {.serde.} = object
    item*: T
var w: PackedWriter
discard encode(w, LocalBox[Hidden](item: Hidden(id: 1, cache: "local")))
discard encode(w, PublicBox[Hidden](item: Hidden(id: 2, cache: "pub")))
