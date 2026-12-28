## Helper module re-exported by s23selowner for selective-import tests (#4).
import sersir

var reexpCodecWrites* {.threadvar.}: int
var reexpCodecReads* {.threadvar.}: int
var reexpWireWrites* {.threadvar.}: int
var reexpWireReads* {.threadvar.}: int
var reexpConvWrites* {.threadvar.}: int
var reexpConvReads* {.threadvar.}: int

type
  ReexpCodec* = object
  ReexpWire* {.serde.} = object
    v*: int
  ReexpHidden* {.serde.} = object
    id*: int
    cache: int
  ReexpConv* = distinct int

proc serialize*[S: Serializer](s: var S; x: int; c: typedesc[ReexpCodec]) {.raises: SerdeFailure.} =
  inc reexpCodecWrites
  serialize(s, x + 100)

proc deserialize*[D: Deserializer](d: var D; t: typedesc[int]; c: typedesc[ReexpCodec]): int {.raises: SerdeFailure.} =
  inc reexpCodecReads
  deserialize(d, int) - 100

proc toWire*(x: int; w: typedesc[ReexpWire]): ReexpWire =
  inc reexpWireWrites
  ReexpWire(v: x + 10)

proc fromWire*(x: ReexpWire; t: typedesc[int]): int =
  inc reexpWireReads
  x.v - 10

func toWire*(x: int; w: typedesc[seq[ReexpWire]]): seq[ReexpWire] =
  @[ReexpWire(v: x + 20)]

func fromWire*(x: seq[ReexpWire]; t: typedesc[int]): int =
  if x.len > 0: x[0].v - 20 else: 0

proc toWire*(x: ReexpConv; w: typedesc[int]): int =
  inc reexpConvWrites
  int(x) + 3

proc fromWire*(x: int; t: typedesc[ReexpConv]): ReexpConv =
  inc reexpConvReads
  ReexpConv(x - 3)

func makeReexpHidden*(id: int): ReexpHidden =
  ReexpHidden(id: id, cache: 9)
