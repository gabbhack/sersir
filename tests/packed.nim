## Independent, schema-driven test format. One byte per integer, count or flag;
## records are concatenated values with no names or delimiters.
import sersir

type
  PackedWriter* = object
    data: seq[byte]
  PackedReader* = object
    data: openArray[byte]
    pos: int

# Construct cursor state here, not as the result of a view-returning call:
# a read-only input must not make the cursor position read-only too.
template reader*(source: openArray[byte]): PackedReader = PackedReader(data: source)

proc fromPackedBorrowed*[T: Deserializable[PackedReader]](data: openArray[byte]; t: typedesc[T]): Borrowed[T,
    byte] {.untyped, raises: SerdeFailure.} =
  var d = reader(data)
  result = decodeBorrowed(data, d, T)

func recordMode*(s: PackedWriter): PositionalLayout = PositionalLayout()
func recordMode*(d: PackedReader): PositionalLayout = PositionalLayout()

proc writeInt*(s: var PackedWriter; x: int64) {.raises: SerdeFailure.} =
  if x < 0 or x > 255: reject(outOfRange, "expected one byte")
  s.data.add byte(x)

proc writeBool*(s: var PackedWriter; x: bool) = s.data.add byte(ord(x))
proc writePresence*(s: var PackedWriter; present: bool) = s.writeBool(present)
proc writeChars*(s: var PackedWriter; x: openArray[char]) {.raises: SerdeFailure.} =
  s.writeInt(int64(x.len))
  for c in x: s.data.add byte(c)

proc writeString*(s: var PackedWriter; x: string) {.raises: SerdeFailure.} = s.writeChars(x)
proc writeBytes*(s: var PackedWriter; x: openArray[byte]) {.raises: SerdeFailure.} =
  s.writeInt(int64(x.len))
  for b in x: s.data.add b

proc beginSeq*(s: var PackedWriter; count: int) {.raises: SerdeFailure.} = s.writeInt(int64(count))
proc writeElement*(s: var PackedWriter; index: ElementPosition) = discard
proc endSeq*(s: var PackedWriter) = discard
proc beginRecord*(s: var PackedWriter; count: int) = discard
proc writeField*(s: var PackedWriter; index: RecordPosition; name: string) = discard
proc endRecord*(s: var PackedWriter) = discard
proc finishWrite*(s: var PackedWriter): seq[byte] = move(s.data)

proc readInt*(d: var PackedReader): int64 {.raises: SerdeFailure.} =
  if d.pos >= d.data.len: reject(invalidSyntax, "truncated input")
  result = int64(d.data[d.pos])
  inc d.pos

proc readByteSpan*(d: var PackedReader): ByteSpan {.raises: SerdeFailure.} =
  let count = int(d.readInt())
  result = span(d.data, d.pos, count)
  d.pos += count

proc payload(d: PackedReader; part: ByteSpan): openArray[byte] {.readonlyView.} =
  result = d.data.slice(part)

proc applyBytes*[R](d: var PackedReader;
    consume: proc (bytes: openArray[byte]): R {.raises: SerdeFailure.}): R {.raises: SerdeFailure.} =
  let part = d.readByteSpan()
  result = consume(d.payload(part))

proc readBytes*(d: var PackedReader): seq[byte] {.raises: SerdeFailure.} =
  let part = d.readByteSpan()
  result = @(d.payload(part))

proc readBool*(d: var PackedReader): bool {.raises: SerdeFailure.} =
  let n = d.readInt()
  if n > 1: reject(invalidValue, "invalid flag")
  result = n == 1

proc readPresence*(d: var PackedReader): bool {.framedPresence, raises: SerdeFailure.} = d.readBool()
proc readString*(d: var PackedReader): string {.raises: SerdeFailure.} =
  result = ""
  let part = d.readByteSpan()
  for b in d.payload(part): result.add char(b)

proc openSeq*(d: var PackedReader): ContainerSize {.raises: SerdeFailure.} =
  var n = int(d.readInt())
  when defined(sersirWrongCount): inc n # negative control for the conformance suite
  result = ExactCount(length: n)
proc nextElement*(d: var PackedReader; index: ElementPosition;
    count: ContainerSize): bool {.raises: SerdeFailure.} = int(index) < count.exactSize()
proc closeSeq*(d: var PackedReader) = discard
proc openRecord*(d: var PackedReader) = discard
proc nextField*(d: var PackedReader; index: RecordPosition; count: int): PositionalField =
  if int(index) < count: result = ByIndex(index: index)
  else: result = IndexEnd()
proc closeRecord*(d: var PackedReader) = discard
proc finishRead*(d: var PackedReader) {.raises: SerdeFailure.} =
  if d.pos != d.data.len: reject(trailingData, "unused bytes")
