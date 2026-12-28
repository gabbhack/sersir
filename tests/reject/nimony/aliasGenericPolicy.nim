# id: aliasGenericPolicy
# mode: check
# category: nimony
# expect: Box[int64] does not match constraint T
import sersir, packed
type
  Box*[T] = object
    item*: T
  BoxAlias*[T] {.serde.} = Box[T]
var w: PackedWriter
discard encode(w, BoxAlias[int](item: 1))
