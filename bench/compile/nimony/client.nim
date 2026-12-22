template examine[T](typ: typedesc[T]) {.plugin: "ask".}

type Row = object
  id: int

when defined(useIt): examine(Row)
