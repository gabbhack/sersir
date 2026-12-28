## Owner module declaring direct codecs/wires and re-exporting third-module types (#4).
import sersir, s23time, s23unix, s23iso, s23seldep
import std/opt
from std/tables import Table, getOrDefault
from handlers import GenericOffset
export s23time, s23unix, s23seldep
export IsoText, Table, GenericOffset

var directCodecWrites* {.threadvar.}: int
var directCodecReads* {.threadvar.}: int
var directWireWrites* {.threadvar.}: int
var directWireReads* {.threadvar.}: int

type
  DirectCodec* = object
  DirectWire* {.serde.} = object
    n*: int

  SelectiveEvent* {.serde.} = object
    at* {.with(UnixSeconds).}: DateTime
    updated* {.with(IsoText).}: DateTime
    direct* {.with(DirectCodec).}: int
    reexpC* {.with(ReexpCodec).}: int
    mapped* {.via(DirectWire).}: int
    reexpW* {.via(ReexpWire).}: int
    seqW* {.via(seq[ReexpWire]).}: int
    conv* {.via(int).}: ReexpConv

  WholeDirectVia* {.serde(via(DirectWire)).} = object
    n*: int

  WholeReexpVia* {.serde(via(ReexpWire)).} = object
    n*: int

  WholeReexpWith* {.serde(with(ReexpCodec)).} = object
    n*: int

  SelectiveBox*[T] {.serde.} = object
    at* {.with(UnixSeconds).}: DateTime
    mapped* {.via(ReexpWire).}: int
    item*: T

  Qualified*[T] {.serde.} = object
    tag* {.with(s23seldep.ReexpCodec).}: int
    wire* {.via(s23seldep.ReexpWire).}: int
    wires* {.via(seq[s23seldep.ReexpWire]).}: int
    generic* {.with(handlers.GenericOffset[T]).}: int

  Optional* {.deserialize(via(Opt[int])).} = object
    n*: int
  NamedCount* {.deserialize(via(Table[string, int])).} = object
    n*: int

  WrongQualifier* {.serialize.} = object
    x* {.with(s23unix.ReexpCodec).}: int

  BadSelectiveHidden* {.serde(via(ReexpHidden)).} = object
    n*: int

func fromWire*(x: Opt[int]; t: typedesc[Optional]): Optional = Optional(n: x.get(0))
func fromWire*(x: Table[string, int]; t: typedesc[NamedCount]): NamedCount = NamedCount(n: x.getOrDefault("n"))

proc serialize*[S: Serializer](s: var S; x: int; c: typedesc[DirectCodec]) {.raises: SerdeFailure.} =
  inc directCodecWrites
  serialize(s, x + 1)

proc deserialize*[D: Deserializer](d: var D; t: typedesc[int]; c: typedesc[DirectCodec]): int {.raises: SerdeFailure.} =
  inc directCodecReads
  deserialize(d, int) - 1

proc toWire*(x: int; w: typedesc[DirectWire]): DirectWire =
  inc directWireWrites
  DirectWire(n: x + 2)

proc fromWire*(x: DirectWire; t: typedesc[int]): int =
  inc directWireReads
  x.n - 2

proc toWire*(x: WholeDirectVia; w: typedesc[DirectWire]): DirectWire =
  inc directWireWrites
  DirectWire(n: x.n + 3)

proc fromWire*(x: DirectWire; t: typedesc[WholeDirectVia]): WholeDirectVia =
  inc directWireReads
  WholeDirectVia(n: x.n - 3)

proc toWire*(x: WholeReexpVia; w: typedesc[ReexpWire]): ReexpWire =
  inc reexpWireWrites
  ReexpWire(v: x.n + 4)

proc fromWire*(x: ReexpWire; t: typedesc[WholeReexpVia]): WholeReexpVia =
  inc reexpWireReads
  WholeReexpVia(n: x.v - 4)

proc serialize*[S: Serializer](s: var S; x: WholeReexpWith; c: typedesc[ReexpCodec]) {.raises: SerdeFailure.} =
  inc reexpCodecWrites
  serialize(s, x.n + 5)

proc deserialize*[D: Deserializer](d: var D; t: typedesc[WholeReexpWith]; c: typedesc[ReexpCodec]): WholeReexpWith {.
    raises: SerdeFailure.} =
  inc reexpCodecReads
  WholeReexpWith(n: deserialize(d, int) - 5)

func toWire*(x: BadSelectiveHidden; w: typedesc[ReexpHidden]): ReexpHidden =
  makeReexpHidden(x.n)

func fromWire*(x: ReexpHidden; t: typedesc[BadSelectiveHidden]): BadSelectiveHidden =
  BadSelectiveHidden(n: x.id)

proc makeSelectiveEvent*(): SelectiveEvent =
  SelectiveEvent(
    at: DateTime(unix: 7, iso: "u:7"),
    updated: DateTime(unix: 1, iso: "2026-12-27"),
    direct: 10,
    reexpC: 20,
    mapped: 30,
    reexpW: 40,
    seqW: 50,
    conv: ReexpConv(60)
  )

proc makeSelectiveBox*[T](item: T): SelectiveBox[T] =
  SelectiveBox[T](at: DateTime(unix: 11, iso: "u:11"), mapped: 12, item: item)

proc resetSelectiveCounters*() =
  unixWrites = 0
  unixReads = 0
  isoWrites = 0
  isoReads = 0
  directCodecWrites = 0
  directCodecReads = 0
  directWireWrites = 0
  directWireReads = 0
  reexpCodecWrites = 0
  reexpCodecReads = 0
  reexpWireWrites = 0
  reexpWireReads = 0
  reexpConvWrites = 0
  reexpConvReads = 0

proc checkSelectiveEvent*(ev: SelectiveEvent): bool =
  ev.at.unix == 7 and ev.updated.iso == "2026-12-27" and
    ev.direct == 10 and ev.reexpC == 20 and ev.mapped == 30 and
    ev.reexpW == 40 and ev.seqW == 50 and int(ev.conv) == 60

proc checkSelectiveBoxInt*(b: SelectiveBox[int]): bool =
  b.at.unix == 11 and b.mapped == 12 and b.item == 99

proc selectiveCounts*(): (int, int, int, int, int, int, int, int, int, int, int, int, int, int) =
  (unixWrites, unixReads, isoWrites, isoReads,
   directCodecWrites, directCodecReads, directWireWrites, directWireReads,
   reexpCodecWrites, reexpCodecReads, reexpWireWrites, reexpWireReads,
   reexpConvWrites, reexpConvReads)
