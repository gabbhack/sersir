## Standard single-value codecs, available through `sersir` and `sersir/core`.
## Use [complete-message calls](core.html) at the outer boundary only.
## See also [numeric ranges](numbers.html) and [input-relative spans](borrow.html).
{.feature: "staticContracts".}
import std/opt
import sersir/[protocol, numbers]
export numbers

# Signature witness for generated codecs and the standard Opt reader.
template ssForwarder*() {.pragma.}

proc serialize*[S: Serializer](s: var S; x: bool) {.raises: SerdeFailure.} =
  ## Write a boolean using the adapter's native representation.
  s.writeBool(x)

proc deserialize*[D: Deserializer](d: var D; t: typedesc[bool]): bool {.raises: SerdeFailure.} =
  ## Read a boolean, not an integer or string conversion.
  d.readBool()

proc serialize*[S: Serializer](s: var S; x: string) {.raises: SerdeFailure.} =
  ## Write a string. The adapter owns escaping and text validation.
  s.writeString(x)

proc deserialize*[D: Deserializer](d: var D; t: typedesc[string]): string {.raises: SerdeFailure.} =
  ## Return an owned string. Use `readChars` for a call-scoped slice.
  d.readString()

proc writeChars[S: Serializer](s: var S; x: openArray[char]) {.raises: SerdeFailure.} =
  var text = ""
  text.add x
  s.writeString(text)

proc serialize*[S: Serializer](s: var S; x: openArray[char]) {.raises: SerdeFailure.} =
  ## Borrow for this call. Never assume an arbitrary slice is pre-escaped.
  s.writeChars(x)

# Resolve the implementation before adapter/model overloads enter the call.
# Arrays, including byte arrays, always emit elements; only the byte slice
# and byte sequence overloads may select native binary framing.
proc writeSequence[S: Serializer; T: Serializable[S]](s: var S; x: openArray[T]) {.raises: SerdeFailure.} =
  s.beginSeq(x.len)
  for i, element in x:
    atPath($i):
      s.writeElement(ElementPosition(i))
      serialize(s, element)
  s.endSeq()

type SeqWriter[S, T] = proc(s: var S; x: openArray[T]) {.nimcall, raises: SerdeFailure.}
func sequenceWriter[S: Serializer; T: Serializable[S]](): SeqWriter[S, T] {.inline.} = writeSequence[S, T]

proc writeBytes[S: Serializer](s: var S; x: openArray[byte]) {.raises: SerdeFailure.} =
  sequenceWriter[S, byte]()(s, x)

proc serialize*[S: Serializer](s: var S; x: openArray[byte]) {.raises: SerdeFailure.} =
  ## Borrow bytes for the call. Use native bytes if available, otherwise a sequence.
  s.writeBytes(x)

proc serialize*[S: Serializer; T: Serializable[S]](s: var S; x: Opt[T]) {.raises: SerdeFailure.} =
  ## Write presence and, for `some`, exactly one nested value.
  case x
  of None(): s.writePresence(false)
  of Some(v):
    s.writePresence(true)
    serialize(s, v)

# Select only std/opt.some, but keep the installed library's parameter mode:
# the pinned library takes T and newer revisions take sink T. A fixed proc
# type can silently select the wrong ownership convention.
template optSome[T](inst: typed; args: (T, )): Opt[T] {.plugin: "plugin/stdops".}

proc deserialize*[D: Deserializer; T: Deserializable[D]](d: var D; t: typedesc[Opt[T]]): Opt[T]
    {.ssForwarder, raises: SerdeFailure.} =
  ## Read presence before decoding the child. An explicit null is not a missing field.
  if d.readPresence():
    result = optSome((D, ), (deserialize(d, T), ))
  else: result = none[T]()

# Keep sequence operations separate from model overloads.
func seqView[T](xs: seq[T]): openArray[T] {.inline, readonlyView.} = xs.toOpenArray()
func seqLen[T](xs: seq[T]): int {.inline.} = xs.len
func emptySeq[T](): seq[T] {.inline.} = @[]

proc serialize*[S: Serializer](s: var S; x: seq[byte]) {.raises: SerdeFailure.} =
  s.writeBytes(seqView(x))

proc serialize*[S: Serializer; T: Serializable[S]](s: var S; x: seq[T]) {.raises: SerdeFailure.} =
  ## Write the exact sequence length and elements. A `seq[byte]` prefers native bytes.
  # Test the whole sequence: byte subranges still need element codecs.
  # Explicit delegation must not re-enter a custom seq[byte] overload.
  when seq[T] is seq[byte]:
    s.writeBytes(seqView(seq[byte](x)))
  else:
    sequenceWriter[S, T]()(s, seqView(x))

# Resolve add before a model-owned T participates in overload lookup.
# A sink takes ownership of the fresh item; grow would duplicate it.
type SeqAppend[T] = proc(s: var seq[T]; elem: sink T) {.nimcall.}
func seqAppender[T](): SeqAppend[T] {.inline.} = system.add[T]

func indexName(index: int): string = $index

# Fallback on formats without native bytes. Keep dispatch on the reader
# operation: an outer checked codec may only know D: Deserializer.
proc readBytes[D: Deserializer](d: var D): seq[byte] {.raises: SerdeFailure.} =
  result = @[]
  let count = d.openSeq()
  while d.nextElement(ElementPosition(result.len), count):
    atPath($result.len): result.add deserialize(d, byte)
  d.closeSeq()

proc deserialize*[D: Deserializer](d: var D; t: typedesc[seq[byte]]): seq[byte] {.raises: SerdeFailure.} =
  result = d.readBytes()

proc deserialize*[D: Deserializer; T: Deserializable[D]](d: var D; t: typedesc[seq[T]]): seq[T]
    {.raises: SerdeFailure.} =
  ## Build an owned sequence. Do not preallocate from an untrusted count.
  ## Element failures include the zero-based index.
  when seq[T] is seq[byte]:
    result = seq[T](d.readBytes())
  else:
    let append = seqAppender[T]()
    result = emptySeq[T]()
    let count = d.openSeq()
    while d.nextElement(ElementPosition(seqLen(result)), count):
      atPath(indexName(seqLen(result))):
        (block: append)(result, deserialize(d, T))
    d.closeSeq()

proc applyChars[D: Deserializer; R](d: var D;
    consume: proc (text: openArray[char]): R {.raises: SerdeFailure.}): R {.raises: SerdeFailure.} =
  let tmp = d.readString()
  result = (block: consume)(tmp)

proc applyBytes[D: Deserializer; R](d: var D;
    consume: proc (bytes: openArray[byte]): R {.raises: SerdeFailure.}): R {.raises: SerdeFailure.} =
  let tmp = deserialize(d, seq[byte])
  result = (block: consume)(tmp)

proc readChars*[D: Deserializer; R](d: var D;
    consume: proc (text: openArray[char]): R {.raises: SerdeFailure.}): R {.raises: SerdeFailure.} =
  ## Read one text value and call `consume` synchronously.
  ## Prefer `applyChars`; otherwise hold an owned string for this call. Never
  ## retain the slice or return a result that borrows it: the next read can
  ## invalidate it.
  result = d.applyChars(consume)

proc readByteSlice*[D: Deserializer; R](d: var D;
    consume: proc (bytes: openArray[byte]): R {.raises: SerdeFailure.}): R {.raises: SerdeFailure.} =
  ## Inspect a byte payload for the duration of `consume`.
  ## Use `applyBytes` when available, otherwise decode a `seq[byte]`. Do not
  ## retain the slice.
  result = d.applyBytes(consume)

# Build the enum table strictly from declared members and validate injectivity
# across the whole enum before first operation. Never rely on `$` or parseEnum.
template ssEnumWrite[E](inst: typed; enumType: typedesc[(E, )]; operands: (E, string))
    {.plugin: "plugin/enumcodec".}

template ssEnumRead[E](inst: typed; enumType: typedesc[(E, )]; name: openArray[char]; target: (E, ))
    {.plugin: "plugin/enumcodec".}

proc serialize*[S: Serializer; E: OrdinalEnum](s: var S; x: E) {.raises: SerdeFailure.} =
  ## Write the enum member using its declared string representation or exact member name.
  var text = ""
  ssEnumWrite((S, ), (E, ), (x, text))
  s.writeString(text)

proc serialize*[S: Serializer; E: HoleyEnum](s: var S; x: E) {.raises: SerdeFailure.} =
  ## Write the holey enum member using its declared string representation or exact member name.
  var text = ""
  ssEnumWrite((S, ), (E, ), (x, text))
  s.writeString(text)

proc deserialize*[D: Deserializer; E: OrdinalEnum](d: var D; t: typedesc[E]): E {.raises: SerdeFailure.} =
  ## Match an enum member's declared string representation or exact member name, or reject with `invalidValue`.
  proc match(name: openArray[char]): E {.raises: SerdeFailure.} =
    ssEnumRead((D, ), (E, ), name, (result, ))
  result = d.applyChars(match)

proc deserialize*[D: Deserializer; E: HoleyEnum](d: var D; t: typedesc[E]): E {.raises: SerdeFailure.} =
  ## Match a holey enum member's declared string representation or exact member name, or reject with `invalidValue`.
  proc match(name: openArray[char]): E {.raises: SerdeFailure.} =
    ssEnumRead((D, ), (E, ), name, (result, ))
  result = d.applyChars(match)

# Fixed-size products use sequence framing, including named tuples. Require
# each slot and reject surplus elements before attempting to decode them.
template ssCheckSlot[T](inst: typed; value: (T, )) {.plugin: "plugin/stdops".}

func requireItem(more: bool) {.inline, raises: SerdeFailure.} =
  if not more: reject(invalidValue, "missing element")

proc finishFixed(more: bool; index: int) {.inline, raises: SerdeFailure.} =
  if more:
    atPath($index): reject(invalidValue, "unexpected element")

proc serialize*[S: Serializer; N: static[int]; T: Serializable[S]](s: var S; x: array[N, T])
    {.raises: SerdeFailure.} =
  ## Write a sequence of exactly `N` elements, including for a byte array.
  sequenceWriter[S, T]()(s, x)

proc deserialize*[D: Deserializer; N: static[int]; T: Deserializable[D] and HasDefault](d: var D;
    t: typedesc[array[N, T]]): array[N, T] {.raises: SerdeFailure.} =
  ## Require exactly `N` elements. The destination storage must be defaultable.
  when N == 0:
    result = []
  else:
    when T is (ref) or T is object or T is tuple:
      ssCheckSlot((D, ), (default(T), ))
    result = default(array[N, T])
  let count = d.openSeq()
  var i = 0
  while i < N:
    atPath($i):
      requireItem(d.nextElement(ElementPosition(i), count))
      result[i] = deserialize(d, T)
    inc i
  finishFixed(d.nextElement(ElementPosition(N), count), N)
  d.closeSeq()

# Nimony expands fields() in the instantiating module, even in a checked
# generic. Only the element codec needs that scope.
func countItem(index: var int) {.inline.} = inc index

proc serialize*[S: Serializer; T: tuple](s: var S; x: T) {.raises: SerdeFailure.} =
  ## Write tuple fields as a sequence in declaration order. Names are not emitted.
  var n = 0
  for field in fields(x): countItem(n)
  s.beginSeq(n)
  var i = 0
  for field in fields(x):
    atPath(indexName(i)):
      s.writeElement(ElementPosition(i))
      serialize(s, field)
    countItem(i)
  s.endSeq()

proc deserialize*[D: Deserializer; T: tuple and HasDefault](d: var D; t: typedesc[T]): T
    {.raises: SerdeFailure.} =
  ## Read one element per field into a defaultable tuple. Reject missing or extra elements.
  ssCheckSlot((D, ), (default(T), ))
  result = default(T)
  let count = d.openSeq()
  var i = 0
  for field in fields(result):
    atPath(indexName(i)):
      requireItem(d.nextElement(ElementPosition(i), count))
      field = deserialize(d, typeof(field))
    countItem(i)
  finishFixed(d.nextElement(ElementPosition(i), count), i)
  d.closeSeq()
