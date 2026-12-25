# id: flattenRead
# mode: check
# category: schema
# expect: duplicate read name: old (first field: Root.old; conflicting field: Row.body.part.code)
import sersir, packed
type
  Root = object of RootObj
    old: int
  Part[T] {.flattenable.} = object
    code {.aliases("old").}: T
  Group[T] {.flattenable.} = object
    part {.flatten.}: Part[T]
  Row {.deserialize.} = object of Root
    body {.flatten.}: Group[int]
var d = reader([])
discard decode(d, Row)
