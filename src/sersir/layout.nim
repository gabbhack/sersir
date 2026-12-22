## Runtime operations used by generated record and variant codecs.
import std/opt
import sersir/[protocol, codecs]

template requireNamed*(adapter: untyped) {.untyped.} =
  ## Generated codecs use this guard before a shape-changing operation.
  when not compiles(adapter.namedFields()):
    reject(unsupportedValue, "this schema needs a named record format")

template ignoreValue*(reader: untyped) {.untyped.} =
  when compiles(reader.skipValue()): reader.skipValue()
  else: reject(unsupportedValue, "format cannot skip an unknown value")

# A missing slot differs from a present `none`. The inactive branch needs no
# default(T). Unlike std/opt.some and pattern extraction, both boundaries
# consume their arguments, so sequences pass through without a deep copy.
type FieldSlot[T] = object
  # Grouped slots use array defaults. Never ask the client for default(bool).
  case ready: bool = false
  of false: discard
  of true: value: T

func emptySlot*[T](t: typedesc[T]): FieldSlot[T] = FieldSlot[T](ready: false)
func filled*[T](v: sink T): FieldSlot[T] = FieldSlot[T](ready: true, value: v)
func present*[T](slot: FieldSlot[T]): bool = slot.ready

# Wide readers check before moving. No default(T), implicit copy, or
# unchecked branch access, even if assertions are disabled.
func emptySlots*[N: static[int]; T](): array[N, FieldSlot[T]] = default(array[N, FieldSlot[T]])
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
  for i in 0 ..< slots.len:
    if not slots[i].ready: missing(keys[i])

proc takeField*[T](slot: sink FieldSlot[T]; key: string): T {.raises: SerdeFailure.} =
  if slot.ready: result = slot.value
  else:
    atPath(key): reject(missingField, "missing required field")

proc takeField*[T](slot: sink FieldSlot[Opt[T]]; key: string): Opt[T] =
  if slot.ready: result = slot.value
  else: result = none[T]()

# Externally tagged sums: one constructor key, or a zero-based ordinal for
# adapters without field names. The payload is always one record.
proc openVariant*[S: Serializer](s: var S; name: string; index: int) {.untyped, raises: SerdeFailure.} =
  when compiles(s.namedFields()):
    s.beginRecord(1)
    s.writeField(0, name)
  else: s.writeInt(int64(index))

proc closeVariant*[S: Serializer](s: var S) {.untyped, raises: SerdeFailure.} =
  when compiles(s.namedFields()): s.endRecord()

proc readVariant*[D: Deserializer](d: var D; names: openArray[string]): int {.untyped, raises: SerdeFailure.} =
  when compiles(d.namedFields()):
    d.openRecord()
    case d.nextField(0, 1)
    of ByName(key):
      for i in 0 ..< names.len:
        if names[i] == key: return i
      atPath(key): reject(invalidValue, "unknown constructor")
    else: reject(missingField, "expected constructor name")
  else:
    let tag = d.readInt()
    if tag < 0 or tag >= int64(names.len): reject(invalidValue, "unknown constructor index")
    result = int(tag)

proc finishVariant*[D: Deserializer](d: var D; name: string) {.untyped, raises: SerdeFailure.} =
  when compiles(d.namedFields()):
    case d.nextField(1, 1)
    of NoField(): d.closeRecord()
    of ByName(key):
      atPath(key):
        if name == key: reject(duplicateField, "duplicate constructor")
        reject(invalidValue, "multiple constructors")
    else: reject(invalidValue, "unexpected constructor index")
