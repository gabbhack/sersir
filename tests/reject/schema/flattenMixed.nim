# id: flattenMixed
# mode: check
# category: schema
# expect: flatten excludes other field annotations on Row.part
import sersir, packed
type
  Part {.flattenable.} = object
    id: int
  Row[T] {.serde.} = object
    part {.flatten, defaultValue.}: T
var d = reader([])
discard decode(d, Row[Part])
