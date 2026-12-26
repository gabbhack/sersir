import sersir

type
  Preset* = object
    n*: int
  Tag* = object
  Offset*[T] = object
const settings* = Preset(n: 7)
const memberVal* = settings.n
func omit*[T](v: T): bool = true
func `**`*(a, b: int): int = system.`+`(a, b)
func `-`*(x: Preset): int = system.`-`(x.n)
func root*(): Preset = settings
func value*[T](v: T): T = v
func value*[T](v: seq[T]): T = v[0]
func selected*[T](): int =
  when T is Tag: 5
  else: 0
func makePlus*(): int = 1 + 2
func makePrefix*(): int = -settings
func makeInfix*(): int = 4 ** 3
func makeNested*(): int = root().n + settings.n
func makeExplicit*(): int = system.`+`(1, 2)
func makeConstruct*(): int = Preset(n: settings.n).n
func makeOverloaded*(): int = bindmodels.value[int](3)
func makeBoxField*[T](): T = value[T](5)
proc serialize*[S: Serializer](s: var S; v: int; c: typedesc[Offset[Tag]]) {.raises: SerdeFailure.} = serialize(s, v + 1)
proc deserialize*[D: Deserializer](d: var D; t: typedesc[int]; c: typedesc[Offset[Tag]]): int {.raises: SerdeFailure.} =
  deserialize(d, int) - 1

type
  Item* {.serde.} = object
    member* {.defaultValue: memberVal.}: int
    plus* {.defaultWith(makePlus).}: int
    prefix* {.defaultWith(makePrefix).}: int
    infix* {.defaultWith(makeInfix).}: int
    nested* {.defaultWith(makeNested).}: int
    explicit* {.defaultWith(makeExplicit).}: int
    construct* {.defaultWith(makeConstruct).}: int
    specialized* {.defaultWith(selected[Tag]).}: int
    overloaded* {.defaultWith(bindmodels.makeOverloaded).}: int
  Pred* {.serialize.} = object
    n* {.skipSerializeIf(`omit`[int]).}: int
  Row* {.serde.} = object
    n* {.with(Offset[Tag]).}: int

# Generic declaration pragmas retain references to T and N, even when
# the compiler coalesces the annotations on the specialized field.
type
  Box*[T; N: static[int]] {.deserialize.} = object
    field* {.defaultWith(makeBoxField[T]).}: T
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
    n* {.defaultWith(selected[PrivateArg]).}: int
  Unresolved* {.serde.} = object
    pair* {.defaultValue: default(tuple[x: ClientOnly; y: int]).}: tuple[x: int; y: int]
