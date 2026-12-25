# id: conditionalCollision
# mode: check
# category: schema
# expect: duplicate read name: pin
import sersir, packed
type
  Part[T] {.flattenable.} = object
    when T is bool: flag: T
    else: token {.defaultValue: 17, aliases("pin").}: T
  Row[T] {.deserialize.} = object
    pin: T
    part {.flatten.}: Part[T]
var d = reader([])
discard decode(d, Row[int])
