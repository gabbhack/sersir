## No partially converted model escapes, even when the last operation rejects.
import sersir, packed, checkcalls, std/assertions

type
  Resource = object
    id: int
  Lease = ref Resource
  Batch {.deserialize(validate(complete)).} = object
    items {.via(seq[Lease]), validate(allowed).}: seq[Lease]
    ok: bool
  BatchOut {.serialize.} = object
    items {.via(seq[int]).}: seq[Lease]
    ok: bool

var opened, released: int
func `=wasMoved`(x: var Resource) {.nodestroy, inline.} = x.id = 0
proc `=destroy`(x: Resource) {.sideEffect.} = inc released
proc deserialize*[D: Deserializer](d: var D; t: typedesc[Lease]): Lease {.untyped, raises: SerdeFailure.} =
  let id = deserialize(d, int)
  inc opened
  result = Lease(id: id)
proc fromWire(x: sink seq[Lease]; t: typedesc[seq[Lease]]): seq[Lease] {.raises: SerdeFailure.} =
  if x.len != 2 or x[0].id == 2: reject(invalidValue, "conversion")
  result = x
proc allowed(x: seq[Lease]) {.raises: SerdeFailure.} =
  if x[0].id == 3: reject(invalidValue, "field")
proc complete(x: Batch) {.raises: SerdeFailure.} =
  if not x.ok: reject(invalidValue, "model")
proc toWire(x: seq[Lease]; w: typedesc[seq[int]]): seq[int] {.raises: SerdeFailure.} =
  if x[0].id == 4: reject(invalidValue, "projection")
  result = @[x[0].id, x[1].id]

proc run(data: openArray[byte]; expected: string) =
  var d = reader(data)
  if expected == "projection":
    let item = must(decode(d, Batch))
    let outItem = BatchOut(items: item.items, ok: item.ok)
    var writer = PackedWriter()
    let e = rejected(encode(writer, outItem))
    assert e.message == expected and e.path == "/items" and outItem.items[0].id == 4
  else:
    let e = rejected(decode(d, Batch))
    assert e.message == expected
    assert e.path == (if expected == "model": "" else: "/items")

run([2'u8, 2, 1, 1], "conversion")
run([2'u8, 3, 1, 1], "field")
run([2'u8, 4, 1, 1], "projection")
run([2'u8, 1, 1, 0], "model")
when defined(gcOrc) or defined(gcYrc): GC_fullCollect()
assert opened == 8 and released == opened
{.feature: "assumeSync".}
