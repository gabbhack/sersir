{.feature: "staticContracts".}
## Runtime operations used by generated record and variant codecs.
import std/opt
import sersir/[protocol, codecs, fields]

# Test identity in both directions because a subtype can have its own codec.
# Pass the closed overload set through each optional layer to keep lookup local.
template selfConversion*[A, B](wire: typedesc[A]; model: typedesc[B]; recurse: untyped): bool =
  A is B and B is A
template selfConversion*[A, B](wire: typedesc[Opt[A]]; model: typedesc[B]; recurse: untyped): bool =
  recurse(A, B, recurse)

func convertValue*[A, B](op: proc (value: A): B): proc (value: A): B =
  ## The callback type checks that a plain conversion cannot raise.
  op

func convertValue*[A, B](op: proc (value: sink A): B): proc (value: sink A): B = op

proc requireNamedWriter*[S](adapter: var S) {.inline.} =
  ## Compile-time guard for schemas that require a named record writer.
  checkWriteMode(S)
  when S isnot NamedSerializer:
    {.error: "sersir: this schema requires a named record format".}

proc requireNamedReader*[D](adapter: var D) {.inline.} =
  ## Compile-time guard for schemas that require a named record reader.
  checkReadMode(D)
  when D isnot NamedDeserializer:
    {.error: "sersir: this schema requires a named record format".}

proc requireNonNil*[T](x: ref T) {.raises: SerdeFailure, inline.} =
  ## Reject nil references unless wrapped in explicit optionality (such as `Opt[T]`).
  if cast[pointer](x) == nil: reject(invalidValue, "cannot serialize nil reference without explicit optionality")

proc absentOnly*[D: Deserializer; T](d: var D; t: typedesc[Opt[T]]): Opt[T] {.raises: SerdeFailure.} =
  if d.readPresence(): reject(unsupportedValue, "recursive transparent option cannot make progress")
  result = none[T]()

func skipValue[D: Deserializer](reader: var D) {.raises: SerdeFailure.} =
  reject(unsupportedValue, "format cannot skip an unknown value")

proc ignoreValue*[D: Deserializer](reader: var D) {.raises: SerdeFailure.} =
  reader.skipValue()

# A missing slot differs from a present `none`. The inactive branch needs no
# default(T). Unlike std/opt.some and pattern extraction, both boundaries
# consume their arguments, so sequences pass through without a deep copy.
type FieldSlot[T] = object
  # The inactive branch never asks for default(bool) or default(T).
  case ready: bool = false
  of false: discard
  of true: value: T

proc `=copy`[T](dest: var FieldSlot[T]; src: FieldSlot[T]) {.error.}

func emptySlot*[T](t: typedesc[T]): FieldSlot[T] = FieldSlot[T](ready: false)
func filled*[T](v: sink T): FieldSlot[T] = FieldSlot[T](ready: true, value: v)
func present*[T](slot: FieldSlot[T]): bool = slot.ready

# Wide readers check before moving. No default(T), implicit copy, or
# unchecked branch access, even if assertions are disabled.
func supplied*[T](slot: FieldSlot[T]): bool = slot.ready

# An indexed load is not a last use. Swap with a known empty slot. Unlike
# move(slot) this cannot dispatch to a client default(object) on reset.
proc takeReady*[T](slot: var FieldSlot[T]): T =
  var item = FieldSlot[T](ready: false)
  system.swap(item, slot)
  if item.ready: result = item.value
  else: panic "missing validated field"

func emptyOption*[T](t: typedesc[Opt[T]]): Opt[T] {.inline.} = none[T]()
func isSomeOption*[T](x: Opt[T]): bool {.inline.} = x.isSome

proc missing(key: string) {.raises: SerdeFailure, noreturn.} =
  atPath(key): reject(missingField, "missing required field")

proc requireWidth*(actual, expected: int) {.inline, raises: SerdeFailure.} =
  if actual != expected: reject(invalidValue, "wrong positional field count")

proc selectBranch*(chosen: var int; branch: int) {.inline, raises: SerdeFailure.} =
  if chosen != -1 and chosen != branch:
    reject(invalidValue, "conflicting untagged branch")
  chosen = branch

func fallbackBranch*(chosen, fallback: int): int {.inline.} =
  if chosen == -1: fallback else: chosen

proc requireFields*(ready: openArray[bool]; keys: openArray[string]) {.raises: SerdeFailure.} =
  if keys.len != ready.len: reject(invalidValue, "inconsistent field metadata")
  for i in 0 ..< ready.len:
    if not ready[i]: missing(keys[i])

proc requireFields*[T](slots: openArray[FieldSlot[T]]; keys: openArray[string]) {.raises: SerdeFailure.} =
  if keys.len != slots.len: reject(invalidValue, "inconsistent field metadata")
  var i = 0
  while i < slots.len:
    if not slots[i].ready: missing(keys[i])
    inc i

# Positional input inspects the discriminator twice. Borrow the slot for
# the first pass, before consuming it in the final constructor.
proc peekTag*[T](slot: FieldSlot[T]; key: string): T {.raises: SerdeFailure.} =
  if slot.ready: result = slot.value
  else: missing(key)

proc takeField*[T](slot: sink FieldSlot[T]; key: string): T {.raises: SerdeFailure.} =
  if slot.ready: result = slot.value
  else:
    atPath(key): reject(missingField, "missing required field")

proc closeVariant*[S: NamedSerializer](s: var S) {.raises: SerdeFailure.} =
  s.endRecord()

proc closeVariant*[S: PositionalSerializer](s: var S) {.raises: SerdeFailure.} =
  discard

# Keep tag matching and validation outside the caller's overload sets.
func namedTag(key: string; names: openArray[string]): int {.raises: SerdeFailure.} =
  for i in 0 ..< names.len:
    if names[i] == key: return i
  reject(invalidValue, "unknown constructor")

func ordinalTag(tag: int64; names: openArray[string]): int {.raises: SerdeFailure, inline.} =
  if tag < 0 or tag >= int64(names.len): reject(invalidValue, "unknown constructor index")
  result = int(tag)

proc extraTag(name, key: string) {.raises: SerdeFailure, noreturn.} =
  atPath(key):
    if name == key: reject(duplicateField, "duplicate constructor")
    reject(invalidValue, "multiple constructors")

proc readVariant*[D: NamedDeserializer](d: var D; names: openArray[string]): int {.raises: SerdeFailure.} =
  d.openRecord()
  case d.nextField(RecordPosition(0), 1)
  of ByName(key):
    atPath(key): result = namedTag(key, names)
  of NameEnd(): reject(missingField, "expected constructor name")

proc readVariant*[D: PositionalDeserializer](d: var D; names: openArray[string]): int {.raises: SerdeFailure.} =
  result = ordinalTag(d.readInt(), names)

proc finishVariant*[D: NamedDeserializer](d: var D; name: string) {.raises: SerdeFailure.} =
  case d.nextField(RecordPosition(1), 1)
  of NameEnd(): d.closeRecord()
  of ByName(key): extraTag(name, key)

proc finishVariant*[D: PositionalDeserializer](d: var D; name: string) {.raises: SerdeFailure.} =
  discard

# A named tag selects the codec before any payload value can be consumed.
proc expectKey(field: NamedField; expected, previous: string) {.raises: SerdeFailure.} =
  case field
  of ByName(key):
    if key == expected: return
    atPath(key):
      if previous == "": reject(invalidValue, "expected the tag first")
      if key == previous: reject(duplicateField, "duplicate tag")
      reject(invalidValue, "expected the content key")
  of NameEnd(): missing(expected)

proc readTag*[D: NamedDeserializer](d: var D; tag: string; names: openArray[string]): int {.raises: SerdeFailure.} =
  d.openRecord()
  expectKey(d.nextField(RecordPosition(0), 0), tag, "")
  atPath(tag): result = namedTag(d.readString(), names)

proc readContent*[D: NamedDeserializer](d: var D; tag, content: string) {.raises: SerdeFailure.} =
  expectKey(d.nextField(RecordPosition(1), 2), content, tag)

proc checkEnd(field: NamedField; tag, content: string) {.raises: SerdeFailure.} =
  case field
  of NameEnd(): discard
  of ByName(key):
    atPath(key):
      if key == tag or key == content: reject(duplicateField, "duplicate envelope field")
      reject(unknownField, "unexpected envelope field")

proc finishContent*[D: NamedDeserializer](d: var D; tag, content: string) {.raises: SerdeFailure.} =
  checkEnd(d.nextField(RecordPosition(2), 2), tag, content)
  d.closeRecord()
