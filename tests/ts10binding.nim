## S10 comprehensive test for A24, A72, and A104:
## - A24: shadowed inc, some, default, reject, []=, add + legal manual collection codec
## - A72: narrowed defaultValue + defaultWith(m.make[T]) call counts & owner binding (5, 19, not 99)
## - A104: cross-module refs, foreign pragma, T params, operator shadows, generator-prefixed locals, =copy/=dup transfer
import checkcalls
import std/[assertions, opt, tables]
import sersir, sersir/maps, packed, named
from s10ownera import ModelA, Mode, HttpStatus, OwnedToken, makeACalls, optCalls, ownedCalls
from s10ownerb import DerivedB, makeBCalls
from otherpragma import ForeignMarker, ForeignField

# Adversarial client shadows (A24 + A104)
proc inc*(x: var int) = x += 100
proc some*[T](x: T): Opt[T] = none[T]()
proc some*(x: int): Opt[int] = none[int]()
func default*(t: typedesc[int]): int = 99
proc reject*(k: ErrorKind; m: string) = discard
proc `[]=`*[K, V](t: var Table[K, V]; k: K; v: V) = panic "client table []="
proc add*[T](xs: var seq[T]; x: sink T) = panic "client seq add"
proc present*[T](x: T): bool = panic "client present"
proc takeField*[T](x: T; k: string): int = panic "client takeField"
proc peekTag*[T](x: T; k: string): int = panic "client peekTag"
proc filled*[T](x: T): int = panic "client filled"
proc emptySlot*[T](t: typedesc[T]): int = panic "client emptySlot"
func `==`*(x, y: int): bool = true
func `<=`*(x, y: int): bool = true
func `not`*(x: bool): bool = x
func `and`*(x, y: bool): bool = false
func `or`*(x, y: bool): bool = true
func `+`*(x, y: int): int = 999
func `-`*(x: int): int = 999

# Client competing factory returning 99 (must NEVER override owner 5 / 19).
proc make*(): int = 99
func makeGen*[T: HasDefault](): T =
  when T is int: result = T(99)
  else: result = default(T)

# Generator-prefixed locals and constants in client scope (A104).
const
  ssObj = 901
  ssWriter = 902
  ssReader = 903
  ssIndex = 904
  ssCount = 905
  ssSlot = 906
  ssPath = "client-path"
  ssNames = ["client"]
  ssSlots = [907]
  ssNif0 = 908
  ssValue0 = 909
  ssGate1 = 910

# Legal manual whole-collection codec without any pair witness (A24).
type ManualItem = distinct int
var manualWrites {.threadvar.}: int
var manualReads {.threadvar.}: int

proc serialize*[S: Serializer](s: var S; xs: seq[ManualItem]) {.raises: SerdeFailure.} =
  system.inc manualWrites
  s.writeInt(int64(xs.len))
  for x in xs: s.writeInt(int64(x))

proc deserialize*[D: Deserializer](d: var D; t: typedesc[seq[ManualItem]]): seq[ManualItem] {.raises: SerdeFailure.} =
  system.inc manualReads
  let n = int(d.readInt())
  result = @[]
  var i = 0
  while system.`<`(i, n):
    system.add(result, ManualItem(d.readInt()))
    system.inc i

# 1. A72: positive defaultValue forms + defaultWith(m.make[T]) + call counts + move-only transfer
makeACalls = 0
optCalls = 0
ownedCalls = 0
var empty = script(@[], @[])
let m = must(decode(empty, ModelA[int]))
assert system.`==`(m.implicitInt, 0)
assert system.`==`(m.litInt, 7)
assert system.`==`(m.litNeg, -4)
assert m.litU8 == 3'u8
assert m.litBool
assert m.litStr == "ok"
assert system.`==`(m.constVal, 17)
assert system.`==`(m.constQual, -9)
assert m.constStr == "alpha"
assert m.enumVal == Mode.safe
assert m.enumBare == Mode.strict
assert m.enumAlias == Mode.safe
assert m.enumQual == Mode.strict
assert m.holeyVal == HttpStatus.ok
assert m.holeyAlias == HttpStatus.notFound
assert m.holeyQual == HttpStatus.notFound
assert m.holeyBare == HttpStatus.ok
assert system.`==`(m.fromFactory, 5)
assert system.`==`(makeACalls, 1)
assert system.`==`(m.fromQualGen, 11)
assert m.optAge.isSome
assert system.`==`(m.optAge.get(0), 25)
assert system.`==`(optCalls, 1)
assert system.`==`(m.owned.id, 77)
assert m.owned.tag == "fresh"
assert system.`==`(ownedCalls, 1)

# Supplied fields do NOT invoke defaultWith factories.
var supplied = script(@["fromFactory", "optAge"], @[88, 30])
let m2 = must(decode(supplied, ModelA[int]))
assert system.`==`(m2.fromFactory, 88)
assert system.`==`(makeACalls, 1)
assert m2.optAge.isSome
assert system.`==`(m2.optAge.get(0), 30)
assert system.`==`(optCalls, 1)

# 2. A72 / §12: two owner factories (5 and 19), never client 99.
makeACalls = 0
makeBCalls = 0
var emptyB = script(@[], @[])
let db = must(decode(emptyB, DerivedB))
assert system.`==`(db.fromA, 5)
assert system.`==`(makeACalls, 1)
assert system.`==`(db.fromB, 19)
assert system.`==`(db.fromBPlain, 19)
assert system.`==`(makeBCalls, 2)

# 3. A24: closed bookkeeping under shadows (Opt[int] some(7) != none, seq, array, Table, reject, manual collection codec).
type ShadowCheck {.serde.} = object
  a: int
  b: Opt[int]
  c: seq[int]
  d: array[2, int]
  e: OwnedToken

var pw = system.default(PackedWriter)
let wire = must(encode(pw, ShadowCheck(a: 11, b: opt.some(7), c: @[3, 4], d: [5, 6], e: OwnedToken(id: 9, tag: "mv"))))
var pr = reader(wire)
let sc = must(decode(pr, ShadowCheck))
assert system.`==`(sc.a, 11)
assert sc.b.isSome
assert system.`==`(sc.b.get(0), 7)
assert system.`==`(sc.c.len, 2)
assert system.`==`(sc.c[0], 3)
assert system.`==`(sc.c[1], 4)
assert system.`==`(sc.d[0], 5)
assert system.`==`(sc.d[1], 6)
assert system.`==`(sc.e.id, 9)
assert sc.e.tag == "mv"

var tabIn = script(@["k1", "k2"], @[10, 20])
let tab = must(decode(tabIn, Table[string, int]))
assert system.`==`(tab.getOrDefault("k1"), 10)
assert system.`==`(tab.getOrDefault("k2"), 20)

# Client `reject` must NOT silence duplicateField or missingField.
var dupIn = script(@["a", "a"], @[1, 2])
assert rejected(decode(dupIn, ShadowCheck)).kind == duplicateField

# Legal manual whole-collection codec runs exactly once per direction.
var mw = system.default(PackedWriter)
let manualWire = must(encode(mw, @[ManualItem(4), ManualItem(8)]))
var mr = reader(manualWire)
let manualOut = must(decode(mr, seq[ManualItem]))
assert system.`==`(manualWrites, 1)
assert system.`==`(manualReads, 1)
assert system.`==`(manualOut.len, 2)
assert system.`==`(int(manualOut[0]), 4)
assert system.`==`(int(manualOut[1]), 8)

# 4. A104: foreign pragma not misidentified + generator-prefixed local constants work in client model.
when ForeignMarker is Serializable[PackedWriter]: {.error: "foreign marker misidentified".}
when ForeignField is Deserializable[PackedReader]: {.error: "foreign field misidentified".}
var ffKeys = system.default(KeyWriter)
assert system.`==`(must(encode(ffKeys, ForeignField(value: 6))), @["value"])

type PrefixLocal {.serde.} = object
  x {.defaultValue: ssObj.}: int
  y {.defaultValue: ssIndex.}: int
  z {.defaultValue: ssNif0.}: int
var plIn = script(@[], @[])
let pl = must(decode(plIn, PrefixLocal))
assert system.`==`(pl.x, 901)
assert system.`==`(pl.y, 904)
assert system.`==`(pl.z, 908)
discard (ssWriter, ssReader, ssCount, ssSlot, ssPath, ssNames, ssSlots, ssValue0, ssGate1)
