## Untimed, independent of the allocation counter. A lease is cycle-capable
## (so yrc can defer it), but no test creates a cycle or even sets next.
import sersir, sersir_json, sersir_msgpack, std/syncio
from packed import reader

type
  Lease = ref Resource
  Resource = object
    id: int
    next: nil Lease
when defined(sersirLayouts):
  when SersirProtocolVersion >= 4:
    type
      Leases {.serde(transparent).} = object
        values: seq[Lease]
      Group {.flattenable.} = object
        items: Leases
      Batch {.serde.} = ref object
        group {.flatten.}: Group
        ok: bool
  else:
    type
      Leases {.serde(transparent).} = object
        values: seq[Lease]
      Group = object
        items: Leases
      Batch {.serde.} = ref object
        group {.flatten.}: Group
        ok: bool
  template items(x: Batch): untyped = x.group.items.values
else:
  type Batch {.serde.} = ref object
    items: seq[Lease]
    ok: bool

var opened, closed: array[2, int]

func `=wasMoved`(x: var Resource) {.nodestroy, inline.} = zeroMem(addr x, sizeof(x))
proc `=destroy`(x: Resource) {.sideEffect.} =
  inc closed[x.id]
  `=destroy`(x.next)

proc deserialize*[D: Deserializer](d: var D; t: typedesc[Lease]): Lease {.untyped, raises: SerdeFailure.} =
  let id = deserialize(d, int)
  result = Lease(id: id)
  inc opened[id]

proc drain*() =
  when defined(gcOrc) or defined(gcYrc): GC_fullCollect()

proc success(batch: Batch; mode: int) =
  if mode != 0 or not batch.ok or batch.items.len != 2 or batch.items[0].id != 0 or batch.items[1].id != 1:
    panic "wrong batch"

proc failure(e: SerdeError; mode: int; bad: ErrorKind) =
  if mode == 0 or e.message.len == 0: panic "unexpected failure"
  if mode == 1 and (e.kind != bad or e.path != "/ok"): panic "wrong late field failure"
  if mode == 2 and (e.kind != trailingData or e.path != ""): panic "wrong finalization failure"

template check(call, mode, bad: untyped) {.untyped.} =
  when SersirProtocolVersion == 1:
    case call
    of Ok(batch): success(batch, mode)
    of Err(e): failure(e, mode, bad)
  else:
    try: success(call, mode)
    except SerdeFailure as e: failure(diagnostic(e), mode, bad)

proc acquire(format, mode: int) =
  const
    flags = [1'u8, 2, 1]
    mpFlags = [0xc3'u8, 2, 0xc3]
    tails = ["true}", "2}", "true}0"]
  case format
  of 0:
    let input = [2'u8, 0, 1, flags[mode], 0]
    var d = reader(input.toOpenArray(0, (if mode == 2: 4 else: 3)))
    check(decode(d, Batch), mode, invalidValue)
  of 1:
    let input = "{\"items\":[0,1],\"ok\":" & tails[mode]
    check(fromJson(input, Batch), mode, wrongType)
  else:
    let input = [0x82'u8, 0xa5, 105, 116, 101, 109, 115, 0x92, 0, 1, 0xa2, 111, 107, mpFlags[mode], 0]
    check(fromMsgPack(input.toOpenArray(0, (if mode == 2: 14 else: 13)), Batch), mode, wrongType)

proc checkLifetime*() =
  drain()
  for n in [1, 8192]:
    for format in 0 ..< 3:
      for mode in 0 ..< 3:
        opened = [0, 0]
        closed = [0, 0]
        for i in 0 ..< n: acquire(format, mode)
        let prompt = closed[0] + closed[1]
        drain()
        echo "cleanup ", format, " ", mode, " ", n, " ", prompt, " ", closed[0] + closed[1]
        if opened != [n, n] or closed != opened: panic "lease imbalance"

{.feature: "assumeSync".} # All probes and destructors run on the same thread.
