## Acquire one resource per item. Neither field staging nor a failing
## finishRead may publish a partial value or retain those resources.
import sersir, packed, std/assertions

var opened, closed: int

type
  Resource = object
    id: int
  Lease = ref Resource
  Batch {.serde.} = object
    items {.renamed("a/b~c").}: seq[Lease]
    valid: bool

  Box[T] {.serde(transparent).} = object
    inner: T
  Group {.flattenable.} = object
    items {.renamed("a/b~c").}: Box[seq[Lease]]
  Projected {.serde.} = object
    group {.flatten.}: Group
    valid: bool

func `=wasMoved`(x: var Resource) {.nodestroy, inline.} = x.id = 0
proc `=destroy`(x: Resource) {.sideEffect.} = inc closed
proc deserialize*[D: Deserializer](d: var D; t: typedesc[Lease]): Lease {.untyped, raises: SerdeFailure.} =
  let id = deserialize(d, int)
  if id == 0: reject(invalidValue, "empty lease")
  inc opened
  result = Lease(id: id)

proc read[T: Deserializable[PackedReader]](data: openArray[byte]; model: typedesc[T]): T {.untyped,
    raises: SerdeFailure.} =
  var d = reader(data)
  result = decode(d, T)

proc check(data: openArray[byte]; count: int; path: string; kind: ErrorKind): SerdeError =
  let before = opened
  try:
    let batch = read(data, Batch)
    discard batch
    panic "expected SerdeFailure"
  except SerdeFailure as failure:
    result = diagnostic(failure)
  assert opened == before + count and closed == opened
  assert result.kind == kind and result.path == path and result.message.len != 0
  try:
    discard read(data, Box[Projected])
    panic "expected SerdeFailure"
  except SerdeFailure as failure:
    let other = diagnostic(failure)
    assert other.kind == result.kind and other.path == path and other.message == result.message
  assert opened == before + 2 * count and closed == opened

let first = check([2'u8, 1, 0, 1], 1, "/a~1b~0c/1", invalidValue)
discard check([2'u8, 1, 2, 9], 2, "/valid", invalidValue)
discard check([2'u8, 1, 2, 1, 0], 2, "", trailingData)
proc recover() =
  try:
    let b = read([2'u8, 1, 2, 1], Batch)
    assert b.items[1].id == 2 and b.valid and opened == closed + 2
    let p = read([2'u8, 1, 2, 1], Box[Projected])
    assert p.inner.group.items.inner[1].id == 2 and p.inner.valid and opened == closed + 4
  except SerdeFailure as failure: panic diagnostic(failure).message
recover()
assert closed == opened and first.message == "empty lease" and first.path == "/a~1b~0c/1"

# A failed tail check must also release a view before the input is reused.
var input = @[1'u8, 7, 0]
try:
  discard fromPackedBorrowed(input, ByteSpan)
  panic "expected trailing data"
except SerdeFailure as failure: assert diagnostic(failure).kind == trailingData
input.setLen(2)
try:
  let doc = fromPackedBorrowed(input, ByteSpan)
  assert cast[uint](addr doc[doc.value][0]) == cast[uint](addr input[1])
except SerdeFailure as failure: panic diagnostic(failure).message

{.feature: "assumeSync".}
