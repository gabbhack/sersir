# id: r2FlattenUntaggedNonSumWrite
# mode: check
# category: schema
# expect: sersir: sum layout requires a native sum on Plain
import sersir, named
type
  Plain {.serde(flattenable, untagged).} = object
    x: int
  Host {.serde.} = object
    part {.flatten.}: Plain
var w: KeyWriter
discard encode(w, Host(part: Plain(x: 1)))
