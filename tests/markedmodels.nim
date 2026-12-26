import sersir

type
  UserIn* {.deserialize(renameAll(SnakeCase)).} = object
    userId*: int
    visits* {.renamed("n"), defaultValue: 3.}: int
    password*: int
  UserOut* {.serialize(renameAll(SnakeCase)).} = object
    userId*: int
    visits* {.renamed("n").}: int
    password* {.skipSerializing.}: int
  Box*[T] {.serde.} = object
    item*: T
  BoxOut*[T] {.serialize.} = object
    item*: T
  BoxIn*[T] {.deserialize.} = object
    item*: T
  Response* {.serialize.} = object
    id*: int
    token* {.skipped.}: string
  Request* {.deserialize.} = object
    id*: int

# Ordinary declarations are visible during signature checking.
proc make*(): UserOut = UserOut(userId: 7, visits: 9, password: 42)

# Registration and instantiation are in different modules.
type
  Local* {.serde.} = object
    private {.included.}: int
  Base*[T] {.serde.} = object of RootObj
    inherited {.included.}: T
  Unmarked* = object
    value*: int
  Private* = object
    hidden: int
  BareBase = object of RootObj
    hidden {.included.}: int
  PublicChild* {.serde.} = object of BareBase
    child*: int

proc first*(x: Base[int]): int = x.inherited

type ShiftCodec* = object
proc serialize*[S: Serializer](s: var S; v: int; c: typedesc[ShiftCodec]) {.raises: SerdeFailure.} = serialize(s, v + 1)
proc deserialize*[D: Deserializer](d: var D; t: typedesc[int]; c: typedesc[ShiftCodec]): int {.raises: SerdeFailure.} =
  deserialize(d, int) - 1

type Custom* {.serde.} = object
  id* {.with(ShiftCodec).}: int

type PrivateBox*[T] = object
  secret: T

type
  PublicOnly* {.serialize(skipPrivate).} = object
    id*: int
    internal: string
  PublicWrite* {.serialize(skipPrivateSerializing).} = object
    id*: int
    internal: string
  Excluded* {.serialize.} = object
    id*: int
    internal {.skipSerializing.}: string
  HiddenTag* {.skipPrivate.} = object
    case kind {.untagged.}: bool
    of true: a*: int
    else: b*: int
