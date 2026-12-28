# id: flattenOption
# mode: check
# category: schema
# expect: cannot flatten an optional or variant record on Row.part
import sersir, packed, std/opt
type
  Part {.flattenable.} = object
    id: int
  Row {.serde.} = object
    part {.flatten.}: Opt[Part]
var d = reader([])
discard decode(d, Row)
