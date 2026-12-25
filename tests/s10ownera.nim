## Owner module A for S10 (A24, A72, A104) binding isolation and grammar tests.
import std/opt
import sersir

type
  Mode* = enum
    fast, safe, strict
  ModeAlias* = Mode

  HttpStatus* = enum
    ok = 200
    notFound = 404
  HttpStatusAlias* = HttpStatus

  # Move-only payload to verify =copy/=dup ownership transfer (A104).
  OwnedToken* {.serde.} = object
    id*: int
    tag*: string

proc `=copy`*(dest: var OwnedToken; src: OwnedToken) {.error.}

const
  BaseNum* = 17
  NegNum* = -9
  PrefixTag* = "alpha"

var makeACalls* {.threadvar.}: int
var optCalls* {.threadvar.}: int
var ownedCalls* {.threadvar.}: int

proc make*(): int =
  system.inc makeACalls
  result = 5

func makeGen*[T: HasDefault](): T =
  when T is int: result = T(11)
  else: result = default(T)

proc makeOptAge*(): Opt[int] =
  system.inc optCalls
  result = some(25)

proc makeOwned*(): OwnedToken =
  system.inc ownedCalls
  result = OwnedToken(id: 77, tag: "fresh")

type
  BaseA* {.serde.} = object of RootObj
    fromA* {.defaultWith(s10ownera.make).}: int

  ModelA*[T] {.serde.} = object
    implicitInt* {.defaultValue.}: int
    litInt* {.defaultValue: 7.}: int
    litNeg* {.defaultValue: -4.}: int
    litU8* {.defaultValue: 3'u8.}: uint8
    litBool* {.defaultValue: true.}: bool
    litStr* {.defaultValue: "ok".}: string
    constVal* {.defaultValue: BaseNum.}: int
    constQual* {.defaultValue: s10ownera.NegNum.}: int
    constStr* {.defaultValue: PrefixTag.}: string
    enumVal* {.defaultValue: Mode.safe.}: Mode
    enumBare* {.defaultValue: strict.}: Mode
    enumAlias* {.defaultValue: ModeAlias.safe.}: Mode
    enumQual* {.defaultValue: s10ownera.Mode.strict.}: Mode
    holeyVal* {.defaultValue: HttpStatus.ok.}: HttpStatus
    holeyAlias* {.defaultValue: HttpStatusAlias.notFound.}: HttpStatus
    holeyQual* {.defaultValue: s10ownera.HttpStatus.notFound.}: HttpStatus
    holeyBare* {.defaultValue: ok.}: HttpStatus
    fromFactory* {.defaultWith(make).}: int
    fromQualGen* {.defaultWith(s10ownera.makeGen[T]).}: T
    optAge* {.defaultWith(makeOptAge).}: Opt[int]
    owned* {.defaultWith(makeOwned).}: OwnedToken
