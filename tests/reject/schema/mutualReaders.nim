# id: mutualReaders
# mode: check
# category: schema
# expect: deserialize cycle
import sersir, packed
type
  A[T] {.deserialize(transparent).} = ref object
    b: B[T]
  B[T] {.deserialize(transparent).} = ref object
    a: A[T]
var d = reader([])
discard decode(d, A[int])
