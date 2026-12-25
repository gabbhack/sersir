import sersir

func pick*[T](v: T): int = 42
func hide*[T](v: T): bool = true
template take*[T](r: untyped): T = T(deserialize(r, int) + 2)

type
  Key*[T] = distinct T
  Number*[T] = T
  Inner* {.serde.} = object
    flag*: bool

func factory*(): Inner = default(Inner)

type
  Converted* {.deserialize.} = object
    direct* {.defaultValue: Key[int](12), skipDeserializing.}: Key[int]
    qualified* {.defaultValue: (callowner.Key[int])(13), skipDeserializing.}: Key[int]
    alias* {.defaultValue: Number[int](14).}: int
    nested* {.defaultValue: factory().}: Inner
    scalar* {.defaultValue.}: bool
  Calls*[T] = object
    plain* {.defaultValue: pick(default(T)).}: int
    grouped* {.defaultValue: ((pick))(v = default(T)).}: int
    named* {.defaultValue: (callowner.pick)(default(T)).}: int
    applied* {.defaultValue: ((pick[T]))(default(T)).}: int
    qualified* {.defaultValue: (callowner.pick)[T](default(T)).}: int
    whole* {.defaultValue: (pick(default(T))).}: int
  ReadHooks*[T] {.deserialize.} = object
    n* {.deserializeWith((take[int])).}: int
  WriteHooks*[T] {.serialize.} = object
    n* {.skipSerializeIf((hide[T])).}: int

deriveDeserialize(Calls)
