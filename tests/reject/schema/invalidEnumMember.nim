# id: invalidEnumMember
# mode: check
# category: schema
# expect: sersir: unsupported defaultValue expression on Config.mode; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)
import sersir, named
type Mode = enum easy, hard
func client(t: typedesc[Mode]): Mode = hard
type Config {.serde.} = object
  mode {.defaultValue: Mode.client.}: Mode
var r = script(@[], @[])
discard decode(r, Config)
