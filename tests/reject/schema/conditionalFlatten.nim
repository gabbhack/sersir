# id: conditionalFlatten
# mode: check
# category: schema
# expect: flatten excludes other field annotations
import sersir, packed
type
  Part {.flattenable.} = object
    value: int
  Row[T] {.serde.} = object
    when T is bool: flag: T
    elif T is int: part {.flatten, skipped.}: Part
var d = reader([])
discard decode(d, Row[int])
