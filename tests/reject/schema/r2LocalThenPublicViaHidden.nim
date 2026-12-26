# id: r2LocalThenPublicViaHidden
# mode: check
# category: schema
# expect: sersir: private field Hidden.cache on public boundary (reached via PublicEnv) requires an explicit owner policy
import sersir, packed
type
  Hidden {.serde.} = object
    id*: int
    cache: int
  LocalEnv {.serde(via(Hidden)).} = object
    data*: int
  PublicEnv* {.serde(via(Hidden)).} = object
    data*: int
func toWire(x: LocalEnv; w: typedesc[Hidden]): Hidden = Hidden(id: x.data, cache: 9)
func toWire(x: PublicEnv; w: typedesc[Hidden]): Hidden = Hidden(id: x.data, cache: 9)
var w1: PackedWriter
discard encode(w1, LocalEnv(data: 1))
var w2: PackedWriter
discard encode(w2, PublicEnv(data: 1))
