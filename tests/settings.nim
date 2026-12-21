import sersir

type
  Preset* = object
    n*: int
  Role* = enum guest, user, admin
  Money* = object
    cents*: int

# Neither the file name nor another export makes `settings.n` a module lookup.
const settings* = Preset(n: 7)
const n* = 99
func plain*(): int = settings.n
func default*(t: typedesc[Role]): Role = Role.user
func `+`*(a, b: Money): Money = Money(cents: a.cents + b.cents)
func value*(n: int): int = n

type
  Record* {.serde.} = object
    member* {.defaultValue: settings.n.}: int
    amount* {.defaultValue: 1 + 2.}: int
    named* {.defaultValue: value(n = 4).}: int
    own* {.defaultValue: Money(cents: 2) + Money(cents: 5), skipDeserializing.}: Money
  Account* {.serde.} = object
    implicit* {.defaultValue.}: Role
    excluded* {.skipped.}: Role
    explicit* {.defaultValue: default(Role).}: Role
    writeOnly* {.skipDeserializing.}: Role
    count* {.defaultValue.}: int
    pair* {.skipped.}: (int, int)
    nums* {.skipped.}: array[2, int]
  MissingCodec* = object
  Unimplemented* {.serde.} = object
    n* {.deserWith(MissingCodec).}: int
