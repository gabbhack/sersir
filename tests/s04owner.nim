## Owner declarations for visibility and default factory tests.
import sersir
import s04other

var ownerMakeCalls* {.threadvar.}: int

proc make*(): int =
  inc ownerMakeCalls
  result = 19

type
  # field 1 owner factory (make=19) + field 2 owner factory (s04other.make=5) inside Box[T].
  OwnedPair* {.serde.} = object of OtherBase
    localVal* {.defaultWith(make).}: int

  Box*[T] {.serde.} = object
    item*: T
    tag* {.defaultWith(make).}: int

  # Grouped markers control field access across module boundaries.
  ModelIncluded* {.serde.} = object
    number*: int
    secret {.included.}: int

  ModelSkipped* {.serde.} = object
    number*: int
    secret {.skipped, defaultValue: 19.}: int

  ModelSkipPrivate* {.serde(skipPrivate).} = object
    number*: int
    secret {.defaultValue: 19.}: int

  # Positive control: exported field without `included`.
  ModelExportedControl* {.serde.} = object
    number*: int
    secret*: int

  # unmarked foreign type with private field (client cannot derive or construct).
  OpaquePrivate* = object
    number*: int
    secret: int

  # owner uses `{.serde(skipPrivate).}` while client declares a type named `skipPrivate`.
  SkipPrivateModel* {.serde(skipPrivate).} = object
    id*: int
    hidden {.defaultValue: 11.}: int

  # exported generic ref object, inherited ref base, and nested `when`.
  RefBase*[T] {.serde(renameAll(SnakeCase)).} = ref object of RootObj
    baseId*: int
    payload*: T

  RefDerived*[T] {.serde(renameAll(SnakeCase)).} = ref object of RefBase[T]
    when sizeof(T) > 0:
      when T is int:
        intTag*: int
      else:
        textTag*: string
    label*: string

  EmptyRef* {.serde.} = ref object

proc makeModelIncluded*(n = 7; s = 5): ModelIncluded =
  ModelIncluded(number: n, secret: s)
proc secretValue*(x: ModelIncluded): int = x.secret

proc makeModelSkipped*(n = 7; s = 5): ModelSkipped =
  ModelSkipped(number: n, secret: s)
proc secretValue*(x: ModelSkipped): int = x.secret

proc makeModelSkipPrivate*(n = 7; s = 5): ModelSkipPrivate =
  ModelSkipPrivate(number: n, secret: s)
proc secretValue*(x: ModelSkipPrivate): int = x.secret

proc makeSkipPrivateModel*(id = 3; h = 77): SkipPrivateModel =
  SkipPrivateModel(id: id, hidden: h)
proc hiddenValue*(x: SkipPrivateModel): int = x.hidden

proc makeOpaque*(n = 1; s = 2): OpaquePrivate =
  OpaquePrivate(number: n, secret: s)
proc opaqueSecret*(x: OpaquePrivate): int = x.secret
