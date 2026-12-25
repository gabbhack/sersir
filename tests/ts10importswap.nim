## A104 import-order swap control: import owner modules BEFORE sersir/std/named/packed.
from s10ownerb import DerivedB, makeBCalls
from s10ownera import ModelA, Mode, HttpStatus, OwnedToken, makeACalls, optCalls, ownedCalls
from otherpragma import ForeignMarker, ForeignField
import named, packed
import sersir/maps, sersir
import std/[tables, opt, assertions]
import checkcalls

proc inc*(x: var int) = x += 100
proc some*[T](x: T): Opt[T] = none[T]()
func default*(t: typedesc[int]): int = 99
proc reject*(k: ErrorKind; m: string) = discard
proc `[]=`*[K, V](t: var Table[K, V]; k: K; v: V) = panic "client table []="
proc add*[T](xs: var seq[T]; x: sink T) = panic "client seq add"
func `<`*(x, y: int): bool = true
func `<=`*(x, y: int): bool = true
func `+`*(x, y: int): int = 999
func `-`*(x: int): int = 999
proc make*(): int = 99

makeACalls = 0
makeBCalls = 0
optCalls = 0
ownedCalls = 0

var emptyB = script(@[], @[])
let db = must(decode(emptyB, DerivedB))
assert db.fromA == 5 and makeACalls == 1
assert db.fromB == 19 and db.fromBPlain == 19 and makeBCalls == 2

var emptyA = script(@[], @[])
let ma = must(decode(emptyA, ModelA[int]))
assert ma.implicitInt == 0 and ma.constVal == 17 and ma.constQual == -9
assert ma.enumVal == Mode.safe and ma.holeyVal == HttpStatus.ok and ma.holeyQual == HttpStatus.notFound
assert ma.fromFactory == 5 and makeACalls == 2
assert ma.fromQualGen == 11 and ma.optAge.isSome and ma.optAge.get(0) == 25 and optCalls == 1
assert ma.owned.id == 77 and ma.owned.tag == "fresh" and ownedCalls == 1

when ForeignMarker is Serializable[PackedWriter]: {.error: "foreign marker misidentified".}
when ForeignField is Deserializable[PackedReader]: {.error: "foreign field misidentified".}
