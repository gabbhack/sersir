## Plugin-free derivation for flat, defaultable records.
import std/opt
import sersir/[protocol, codecs]

func fieldCount[T: object](x: T): int =
  result = 0
  for value in fields(x): inc result

proc serializeRecord[S: Serializer; T: object](s: var S; x: T) {.untyped, raises: SerdeFailure.} =
  s.beginRecord(fieldCount(x))
  var i = 0
  for name, value in fieldPairs(x):
    atPath(name):
      s.writeField(i, name)
      serialize(s, value)
    inc i
  s.endRecord()

func matches(key: FieldKey; name: string; slot: int): bool =
  case key
  of ByName(k): result = k == name
  of ByIndex(i): result = i == slot
  of NoField(): result = false

func requiredField*[T](value: T): bool = true
func requiredField*[T](value: Opt[T]): bool = false

# Common records need only a machine word. Wider schemas spill safely.
type Seen = object
  mask: uint64
  extra: seq[bool]

proc initSeen(s: out Seen; count: int) =
  s = Seen(mask: 0'u64, extra: newSeq[bool](max(0, count-64)))

func contains(s: Seen; i: int): bool =
  if i >= 64: result = s.extra[i-64]
  else: result = (s.mask and (1'u64 shl i)) != 0

proc mark(s: var Seen; i: int) =
  if i >= 64: s.extra[i-64] = true
  else: s.mask = s.mask or (1'u64 shl i)

proc deserializeRecord[D: Deserializer; T: object and HasDefault](d: var D; t: typedesc[T]): T {.untyped, raises: SerdeFailure.} =
  result = default(T)
  let count = fieldCount(result)
  var seen: Seen
  initSeen(seen, count)
  d.openRecord()
  var incoming = 0
  while true:
    let key = d.nextField(incoming, count)
    case key
    of NoField(): break
    else: discard
    var found = false
    var i = 0
    for name, value in fieldPairs(result):
      if matches(key, name, i):
        atPath(name):
          if seen.contains(i): reject(duplicateField, "duplicate field")
          value = deserialize(d, typeof(value))
          seen.mark(i)
          found = true
      inc i
    if not found:
      case key
      of ByName(k):
        atPath(k): reject(unknownField, "unknown field")
      else: reject(unknownField, "unknown field index")
    inc incoming
  d.closeRecord()
  var slot = 0
  for name, value in fieldPairs(result):
    if not seen.contains(slot) and requiredField(value):
      atPath(name): reject(missingField, "missing required field")
    inc slot

template deriveSerde*(T: typedesc) {.untyped.} =
  ## Opt in a flat, defaultable record at module scope. All its fields,
  ## including private ones, are part of the schema. Not for variant objects.
  proc serialize*[S: Serializer](s: var S; x: T) {.inject, raises: SerdeFailure.} =
    serializeRecord(s, x)
  proc deserialize*[D: Deserializer](d: var D; t: typedesc[T]): T {.inject, raises: SerdeFailure.} =
    result = deserializeRecord(d, T)
