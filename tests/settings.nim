import sersir, named, std/assertions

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
func makeAmount*(): int = system.`+`(1, 2)
func makeNamed*(): int = value(n = 4)
func makeOwn*(): Money = Money(cents: 2) + Money(cents: 5)
func makeRole*(): Role = default(Role)

type
  Record* {.deserialize.} = object
    member* {.defaultWith(plain).}: int
    amount* {.defaultWith(makeAmount).}: int
    named* {.defaultWith(makeNamed).}: int
    own* {.defaultWith(makeOwn), skipDeserializing.}: Money
  Account* {.deserialize.} = object
    implicit* {.defaultValue.}: Role
    excluded* {.skipped.}: Role
    explicit* {.defaultWith(makeRole).}: Role
    writeOnly* {.skipDeserializing.}: Role
    count* {.defaultValue.}: int
    pair* {.skipped.}: (int, int)
    nums* {.skipped.}: array[2, int]
  MissingCodec* = object
  Unimplemented* {.serde.} = object
    n* {.deserWith(MissingCodec).}: int

proc localSettings*() =
  var empty = script(@[], @[])
  try:
    let m = decode(empty, Record)
    assert m.member == 7 and m.amount == 3 and m.named == 4
    assert m.own.cents == 7
  except SerdeFailure as failure: panic diagnostic(failure).message
