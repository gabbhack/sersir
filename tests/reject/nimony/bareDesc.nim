# id: bareDesc
# mode: check
# category: nimony
# expect: a bare 'typedesc' parameter
type Test[T] = object
  value: T
proc test(T: typedesc): Test[(T, )] = discard
