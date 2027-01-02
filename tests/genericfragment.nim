type IncludedRow*[N: static[int]] {.serde.} = object
  value* {.defaultWith(genericowner.nextValue[N]).}: int
