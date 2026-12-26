# id: unconstrained
# mode: check
# category: nimony
# expect: default(T)
template run[T](): T = default(T)
discard run[int]()
