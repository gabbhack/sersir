## Standard value codecs. No framing or I/O beyond the adapter contract.
import std/opt
import sersir/[protocol, numbers]
export numbers

proc serialize*[S: Serializer](s: var S; x: bool) {.raises: SerdeFailure.} =
  s.writeBool(x)

proc deserialize*[D: Deserializer](d: var D; t: typedesc[bool]): bool {.raises: SerdeFailure.} =
  d.readBool()

proc serialize*[S: Serializer](s: var S; x: string) {.raises: SerdeFailure.} =
  s.writeString(x)

proc deserialize*[D: Deserializer](d: var D; t: typedesc[string]): string {.raises: SerdeFailure.} =
  d.readString()

func ownedText(x: openArray[char]): string =
  result = ""
  result.add x

proc serialize*[S: Serializer](s: var S; x: openArray[char]) {.untyped, raises: SerdeFailure.} =
  ## Borrow for this call. Never assume an arbitrary slice is pre-escaped.
  when compiles(s.writeChars(x)): s.writeChars(x)
  else:
    s.writeString(ownedText(x))

proc writeSequence[S: Serializer; T: Serializable[S]](s: var S; x: openArray[T]) {.raises: SerdeFailure.} =
  s.beginSeq(x.len)
  var i = 0
  while i < x.len:
    atPath($i):
      s.writeElement(i)
      serialize(s, x[i])
    inc i
  s.endSeq()

proc writeItems[S: Serializer; T: Serializable[S]](s: var S; x: openArray[T]) {.untyped, raises: SerdeFailure.} =
  when T is byte:
    when compiles(s.writeBytes(x)):
      s.writeBytes(x)
      return
  writeSequence(s, x)

proc serialize*[S: Serializer](s: var S; x: openArray[byte]) {.raises: SerdeFailure.} =
  writeItems(s, x)

proc serialize*[S: Serializer; T: Serializable[S]](s: var S; x: Opt[T]) {.raises: SerdeFailure.} =
  case x
  of None(): s.writePresence(false)
  of Some(v):
    s.writePresence(true)
    serialize(s, v)

proc deserialize*[D: Deserializer; T: Deserializable[D]](d: var D; t: typedesc[Opt[T]]): Opt[T]
    {.raises: SerdeFailure.} =
  if d.readPresence(): result = some(deserialize(d, T))
  else: result = none[T]()

proc serialize*[S: Serializer; T: Serializable[S]](s: var S; x: seq[T]) {.raises: SerdeFailure.} =
  writeItems(s, x.toOpenArray())

proc readSequence[D: Deserializer; T: Deserializable[D]](d: var D; t: typedesc[T]): seq[T]
    {.raises: SerdeFailure.} =
  result = @[]
  let count = d.openSeq()
  while d.nextElement(result.len, count):
    atPath($result.len):
      result.add deserialize(d, T)
  d.closeSeq()

proc deserialize*[D: Deserializer; T: Deserializable[D]](d: var D; t: typedesc[seq[T]]): seq[T]
    {.untyped, raises: SerdeFailure.} =
  when T is byte:
    when compiles(d.readBytes()): return d.readBytes()
  result = readSequence(d, T)

# A callback reads one contiguous value. Its result must not borrow the
# argument: a stream or an escaped token may need temporary storage.
proc readChars*[D: Deserializer; R](d: var D;
    consume: proc (text: openArray[char]): R {.raises: SerdeFailure.}): R {.untyped, raises: SerdeFailure.} =
  ## Prefer an adapter's direct slice. Otherwise scope the owned string here.
  when compiles(d.applyChars(consume)):
    result = d.applyChars(consume)
  else:
    let tmp = d.readString()
    result = consume(tmp)

proc readByteSlice*[D: Deserializer; R](d: var D;
    consume: proc (bytes: openArray[byte]): R {.raises: SerdeFailure.}): R {.untyped, raises: SerdeFailure.} =
  ## A byte-oriented reader can lend its payload. Other readers decode a sequence.
  when compiles(d.applyBytes(consume)):
    result = d.applyBytes(consume)
  else:
    let tmp = deserialize(d, seq[byte])
    result = consume(tmp)

proc serialize*[S: Serializer; E: OrdinalEnum](s: var S; x: E) {.raises: SerdeFailure.} =
  s.writeString($x)

proc enumMember[E: OrdinalEnum](name: openArray[char]): E {.raises: SerdeFailure.} =
  for member in E:
    if name == $member: return member
  reject(invalidValue, "unknown enum value")

proc deserialize*[D: Deserializer; E: OrdinalEnum](d: var D; t: typedesc[E]): E {.untyped, raises: SerdeFailure.} =
  result = d.readChars(enumMember[E])

# Fixed-size products use sequence framing, including named tuples. Require
# each slot and reject surplus elements before attempting to decode them.
proc requireItem[D: Deserializer](d: var D; index, count: int) {.raises: SerdeFailure.} =
  if not d.nextElement(index, count): reject(invalidValue, "missing element")

proc finishFixed[D: Deserializer](d: var D; index, count: int) {.raises: SerdeFailure.} =
  if d.nextElement(index, count):
    atPath($index): reject(invalidValue, "unexpected element")
  d.closeSeq()

proc serialize*[S: Serializer; N: static[int]; T: Serializable[S]](s: var S; x: array[N, T])
    {.raises: SerdeFailure.} =
  s.beginSeq(N)
  var i = 0
  while i < N:
    atPath($i):
      s.writeElement(i)
      serialize(s, x[i])
    inc i
  s.endSeq()

proc deserialize*[D: Deserializer; N: static[int]; T: Deserializable[D] and HasDefault](d: var D;
    t: typedesc[array[N, T]]): array[N, T] {.raises: SerdeFailure.} =
  result = default(array[N, T])
  let count = d.openSeq()
  var i = 0
  while i < N:
    atPath($i):
      d.requireItem(i, count)
      result[i] = deserialize(d, T)
    inc i
  d.finishFixed(N, count)

# Nimony expands fields() in the instantiating module, even in a checked
# generic. Only the element codec needs that scope.
proc countItem(index: var int) {.inline.} = inc index
func indexName(index: int): string = $index

proc serialize*[S: Serializer; T: tuple](s: var S; x: T) {.raises: SerdeFailure.} =
  var n = 0
  for field in fields(x): countItem(n)
  s.beginSeq(n)
  var i = 0
  for field in fields(x):
    atPath(indexName(i)):
      s.writeElement(i)
      serialize(s, field)
    countItem(i)
  s.endSeq()

proc deserialize*[D: Deserializer; T: tuple and HasDefault](d: var D; t: typedesc[T]): T
    {.raises: SerdeFailure.} =
  result = default(T)
  let count = d.openSeq()
  var i = 0
  for field in fields(result):
    atPath(indexName(i)):
      requireItem(d, i, count)
      field = deserialize(d, typeof(field))
    countItem(i)
  d.finishFixed(i, count)
