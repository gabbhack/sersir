import sersir

type
  Preset* = object
    n*: int
  Tag* = object
  Offset*[T] = object
const settings* = Preset(n: 7)
func omit*[T](v: T): bool = true
func `**`*(a, b: int): int = system.`+`(a, b)
func `-`*(x: Preset): int = system.`-`(x.n)
func root*(): Preset = settings
func value*[T](v: T): T = v
func value*[T](v: seq[T]): T = v[0]
func selected*[T](): int =
  when T is Tag: 5
  else: 0
proc serialize*[S: Serializer](c: typedesc[Offset[Tag]]; v: int; s: var S) {.raises: SerdeFailure.} = serialize(s, v + 1)
proc deserialize*[D: Deserializer](c: typedesc[Offset[Tag]]; d: var D): int {.raises: SerdeFailure.} = deserialize(d, int) - 1

type
  Item* {.serde.} = object
    member* {.defaultValue: settings.n.}: int
    plus* {.defaultValue: 1 + 2.}: int
    prefix* {.defaultValue: -settings.}: int
    infix* {.defaultValue: 4 ** 3.}: int
    nested* {.defaultValue: (root().n + settings.n).}: int
    explicit* {.defaultValue: system.`+`(1, 2).}: int
    construct* {.defaultValue: Preset(n: settings.n).n.}: int
    specialized* {.defaultValue: selected[Tag]().}: int
    overloaded* {.defaultValue: bindmodels.value[int](3).}: int
  Pred* {.serialize.} = object
    n* {.skipSerializeIf(`omit`[int]).}: int
  Row* {.serde.} = object
    n* {.deserWith(Offset[Tag]).}: int

# Generic declaration pragmas retain references to T and N, even when
# the compiler coalesces the annotations on the specialized field.
type
  Box*[T; N: static[int]] {.deserialize.} = object
    field* {.defaultValue: value[T](5).}: T
    size* {.defaultValue: N.}: int
  BoxOut*[T; N: static[int]] {.serialize.} = object
    field* {.skipSerializeIf(omit[T]).}: T
    size*: int

type
  MissingField* {.serde.} = object
    n* {.defaultValue: settings.missing.}: int
  Indexed* {.serde.} = object
    n* {.defaultValue: settings[0].}: int
  PrivateArg = object
  HiddenType* {.serde.} = object
    n* {.defaultValue: selected[PrivateArg]().}: int
  Unresolved* {.serde.} = object
    pair* {.defaultValue: default(tuple[x: ClientOnly; y: int]).}: tuple[x: int; y: int]
