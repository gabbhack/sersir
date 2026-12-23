## Runtime operations used by generated record and variant codecs.
import std/opt
import sersir/[protocol, codecs]

# Test identity in both directions because a subtype can have its own codec.
# Pass the closed overload set through each optional layer to keep lookup local.
template selfConversion*[A, B](wire: typedesc[A]; model: typedesc[B]; recurse: untyped): bool =
  A is B and B is A
template selfConversion*[A, B](wire: typedesc[Opt[A]]; model: typedesc[B]; recurse: untyped): bool =
  recurse(A, B, recurse)

template convertValue*[A, B](op: proc (value: A): B): untyped =
  ## The callback type checks that a plain conversion cannot raise.
  op

template convertValue*[A, B](op: proc (value: sink A): B): untyped = op

template requireNamed*(adapter: untyped) {.untyped.} =
  ## Generated codecs use this guard before a shape-changing operation.
  when compiles(adapter.namedFields()): discard
  else: reject(unsupportedValue, "this schema needs a named record format")

proc absentOnly*[D: Deserializer; T](d: var D; t: typedesc[Opt[T]]): Opt[T] {.untyped, raises: SerdeFailure.} =
  if d.readPresence(): reject(unsupportedValue, "recursive transparent option cannot make progress")
  result = none[T]()

template ignoreValue*(reader: untyped) {.untyped.} =
  when compiles(reader.skipValue()): reader.skipValue()
  else: reject(unsupportedValue, "format cannot skip an unknown value")

# A missing slot differs from a present `none`. The inactive branch needs no
# default(T). Unlike std/opt.some and pattern extraction, both boundaries
# consume their arguments, so sequences pass through without a deep copy.
type FieldSlot[T] = object
  # The inactive branch never asks for default(bool) or default(T).
  case ready: bool = false
  of false: discard
  of true: value: T

func emptySlot*[T](t: typedesc[T]): FieldSlot[T] = FieldSlot[T](ready: false)
func filled*[T](v: sink T): FieldSlot[T] = FieldSlot[T](ready: true, value: v)
func present*[T](slot: FieldSlot[T]): bool = slot.ready

# Wide readers check before moving. No default(T), implicit copy, or
# unchecked branch access, even if assertions are disabled.
func emptySlots*[N: static[int]; T](): array[N, FieldSlot[T]] {.inline, noinit, nodestroy.} =
  # Match system.default(array)'s first-write contract, but do not call
  # an open default(element). Initialize each slot exactly once without
  # reading or destroying uninitialized memory or calling model code.
  var i = 0
  while i < N:
    result[i] = FieldSlot[T](ready: false)
    inc i
func supplied*[T](slot: FieldSlot[T]): bool = slot.ready
func supplied*[T](slot: FieldSlot[Opt[T]]): bool = true

proc takeReady*[T](slot: sink FieldSlot[T]): T =
  if slot.ready: result = slot.value
  else: panic "missing validated field"

proc takeReady*[T](slot: sink FieldSlot[Opt[T]]): Opt[T] =
  if slot.ready: result = slot.value
  else: result = none[T]()

proc missing(key: string) {.raises: SerdeFailure, noreturn.} =
  atPath(key): reject(missingField, "missing required field")

proc requireFields*(ready: openArray[bool]; keys: openArray[string]) {.raises: SerdeFailure.} =
  for i in 0 ..< ready.len:
    if not ready[i]: missing(keys[i])

proc requireFields*[T](slots: openArray[FieldSlot[T]]; keys: openArray[string]) {.raises: SerdeFailure.} =
  var i = 0
  while i < slots.len:
    if not slots[i].ready: missing(keys[i])
    inc i

proc takeField*[T](slot: sink FieldSlot[T]; key: string): T {.raises: SerdeFailure.} =
  if slot.ready: result = slot.value
  else:
    atPath(key): reject(missingField, "missing required field")

proc takeField*[T](slot: sink FieldSlot[Opt[T]]; key: string): Opt[T] =
  if slot.ready: result = slot.value
  else: result = none[T]()

# Keep the literal visible to adapters that precompute the wire key.
# Only generated calls to writeSchemaField are protected from adapter overloads.
# Inline the capability check in openVariant and writeTag instead of nesting it.
template writeSchemaField*(s, index, key: untyped) {.untyped.} =
  when compiles(s.writeStaticField(index, key)): s.writeStaticField(index, key)
  else: s.writeField(index, key)

# Externally tagged sums: one constructor key, or a zero-based ordinal for
# adapters without field names. The payload is always one record.
template openVariant*(s, name, index: untyped) {.untyped.} =
  when compiles(s.namedFields()):
    s.beginRecord(1)
    when compiles(s.writeStaticField(0, name)): s.writeStaticField(0, name)
    else: s.writeField(0, name)
  else: s.writeInt(int64(index))

proc closeVariant*[S: Serializer](s: var S) {.untyped, raises: SerdeFailure.} =
  when compiles(s.namedFields()): s.endRecord()

# Only protocol calls require deferred lookup. Match and validate the tag
# here, not in the instantiating module's overload sets.
proc namedTag(key: string; names: openArray[string]): int {.raises: SerdeFailure.} =
  for i in 0 ..< names.len:
    if names[i] == key: return i
  reject(invalidValue, "unknown constructor")

proc ordinalTag(tag: int64; names: openArray[string]): int {.raises: SerdeFailure, inline.} =
  if tag < 0 or tag >= int64(names.len): reject(invalidValue, "unknown constructor index")
  result = int(tag)

proc extraTag(name, key: string) {.raises: SerdeFailure, noreturn.} =
  atPath(key):
    if name == key: reject(duplicateField, "duplicate constructor")
    reject(invalidValue, "multiple constructors")

proc readVariant*[D: Deserializer](d: var D; names: openArray[string]): int {.untyped, raises: SerdeFailure.} =
  when compiles(d.namedFields()):
    d.openRecord()
    case d.nextField(0, 1)
    of ByName(key):
      atPath(key): result = namedTag(key, names)
    else: reject(missingField, "expected constructor name")
  else: result = ordinalTag(d.readInt(), names)

proc finishVariant*[D: Deserializer](d: var D; name: string) {.untyped, raises: SerdeFailure.} =
  when compiles(d.namedFields()):
    case d.nextField(1, 1)
    of NoField(): d.closeRecord()
    of ByName(key): extraTag(name, key)
    else: reject(invalidValue, "unexpected constructor index")

# A named tag selects the codec before any payload value can be consumed.
template writeTag*(s, tag, name: untyped) {.untyped.} =
  atPath(tag):
    when compiles(s.writeStaticField(0, tag)): s.writeStaticField(0, tag)
    else: s.writeField(0, tag)
    s.writeString(name)

proc expectKey(field: FieldKey; expected, previous: string) {.raises: SerdeFailure.} =
  case field
  of ByName(key):
    if key == expected: return
    atPath(key):
      if previous == "": reject(invalidValue, "expected the tag first")
      if key == previous: reject(duplicateField, "duplicate tag")
      reject(unknownField, "expected the content key")
  of NoField(): missing(expected)
  of ByIndex(i): reject(invalidValue, "expected a named field")

proc readTag*[D: Deserializer](d: var D; tag: string; names: openArray[string]): int {.untyped, raises: SerdeFailure.} =
  d.openRecord()
  expectKey(d.nextField(0, 0), tag, "")
  atPath(tag): result = namedTag(d.readString(), names)

proc readContent*[D: Deserializer](d: var D; tag, content: string) {.untyped, raises: SerdeFailure.} =
  expectKey(d.nextField(1, 2), content, tag)

proc checkEnd(field: FieldKey; tag, content: string) {.raises: SerdeFailure.} =
  case field
  of NoField(): discard
  of ByName(key):
    atPath(key):
      if key == tag or key == content: reject(duplicateField, "duplicate envelope field")
      reject(unknownField, "unexpected envelope field")
  of ByIndex(i): reject(invalidValue, "expected a named field")

proc finishContent*[D: Deserializer](d: var D; tag, content: string) {.untyped, raises: SerdeFailure.} =
  checkEnd(d.nextField(2, 2), tag, content)
  d.closeRecord()
