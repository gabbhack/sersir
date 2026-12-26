# id: s21A69FlattenWithCodec
# mode: check
# category: schema
# expect: sersir: flatten excludes other field annotations on Host.address
import sersir, named, flattenowner
type DummyCodec = object
type Host {.serde.} = object
  address {.flatten, with(DummyCodec).}: Address
var r = script(@[], @[])
discard decode(r, Host)
