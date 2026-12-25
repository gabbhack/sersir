import sersir

func pick*[T: HasDefault](): int = 42
func hide*[T](v: T): bool = true
template take*[T](r: untyped): T = T(deserialize(r, int) + 2)

type
  Key*[T] = distinct T
  Number*[T] = T
  Inner* {.serde.} = object
    flag*: bool

func makeDirect*(): Key[int] = Key[int](12)
func makeQualified*(): Key[int] = (callowner.Key[int])(13)
func makeAlias*(): int = Number[int](14)
func factory*(): Inner = default(Inner)

type
  Converted* {.deserialize.} = object
    direct* {.defaultWith(makeDirect), skipDeserializing.}: Key[int]
    qualified* {.defaultWith(callowner.makeQualified), skipDeserializing.}: Key[int]
    alias* {.defaultWith(makeAlias).}: int
    nested* {.defaultWith(factory).}: Inner
    scalar* {.defaultValue.}: bool
  Calls*[T] = object
    plain* {.defaultWith(pick[T]).}: int
    grouped* {.defaultWith((pick[T])).}: int
    named* {.defaultWith((callowner.pick)[T]).}: int
    applied* {.defaultWith(((pick[T]))).}: int
    qualified* {.defaultWith(callowner.pick[T]).}: int
  ReadHooks*[T] {.deserialize.} = object
    n* {.deserializeWith((take[int])).}: int
  WriteHooks*[T] {.serialize.} = object
    n* {.skipSerializeIf((hide[T])).}: int

deriveDeserialize(Calls)
