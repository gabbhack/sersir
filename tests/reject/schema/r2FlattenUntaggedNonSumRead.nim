# id: r2FlattenUntaggedNonSumRead
# mode: check
# category: schema
# expect: sersir: sum layout requires a native sum on Plain
import sersir, named
type
  Plain {.serde(flattenable, untagged).} = object
    x: int
  Host {.serde.} = object
    part {.flatten.}: Plain
var r = script(@["x"], @[1])
discard decode(r, Host)
