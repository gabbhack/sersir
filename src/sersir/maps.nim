## Dynamic tables. Object fields are names; map keys are values.
import std/tables
import sersir/[protocol, codecs]

# Resolve table operations and counters in checked generics. Only the
# capability probes below and the actual codecs need caller lookup.
proc writeNamed[S: Serializer; T: Serializable[S]](s: var S; x: Table[string, T]) {.raises: SerdeFailure.} =
  s.beginRecord(x.len)
  var i = 0
  for name, value in x.pairs:
    atPath(name):
      s.writeField(i, name)
      serialize(s, value)
    inc i
  s.endRecord()

proc writeMap[S: MapSerializer; K: Keyable and Serializable[S]; T: Serializable[S]](
    s: var S; x: Table[K, T]) {.raises: SerdeFailure.} =
  s.beginMap(x.len)
  var i = 0
  for key, value in x.pairs:
    atPath($i):
      atPath("key"):
        s.writeKey(i)
        serialize(s, key)
      atPath("value"):
        s.writeValue(i)
        serialize(s, value)
    inc i
  s.endMap()

proc serialize*[S: Serializer; K: Keyable and Serializable[S]; T: Serializable[S]](
    s: var S; x: Table[K, T]) {.untyped, raises: SerdeFailure.} =
  when K is string:
    when compiles(s.namedFields()):
      writeNamed(s, x)
      return
  when S is MapSerializer: writeMap(s, x)
  else: reject(unsupportedValue, "format cannot encode these map keys")

proc readNamed[D: Deserializer; T: Deserializable[D]](
    d: var D; t: typedesc[T]): Table[string, T] {.raises: SerdeFailure.} =
  result = initTable[string, T]()
  d.openRecord()
  while true:
    case d.nextField(result.len, 0)
    of NoField(): break
    of ByName(name):
      atPath(name):
        if result.hasKey(name): reject(duplicateField, "duplicate key")
        result[name] = deserialize(d, T)
    of ByIndex(i): reject(invalidValue, "expected a named field")
  d.closeRecord()

proc readKey[D: Deserializer; K: Keyable and Deserializable[D]; T](
    d: var D; table: Table[K, T]): K {.raises: SerdeFailure.} =
  atPath("key"):
    result = deserialize(d, K)
    if table.hasKey(result): reject(duplicateField, "duplicate key")

proc readMap[D: MapDeserializer; K: Keyable and Deserializable[D]; T: Deserializable[D]](
    d: var D; t: typedesc[Table[K, T]]): Table[K, T] {.raises: SerdeFailure.} =
  result = initTable[K, T]()
  let count = d.openMap()
  var i = 0
  while d.nextKey(i, count):
    atPath($i):
      let key = readKey(d, result)
      atPath("value"):
        d.nextValue(i)
        result[key] = deserialize(d, T)
    inc i
  d.closeMap()

proc deserialize*[D: Deserializer; K: Keyable and Deserializable[D]; T: Deserializable[D]](
    d: var D; t: typedesc[Table[K, T]]): Table[K, T] {.untyped, raises: SerdeFailure.} =
  when K is string:
    when compiles(d.namedFields()): return readNamed(d, T)
  when D is MapDeserializer: result = readMap(d, t)
  else: reject(unsupportedValue, "format cannot decode these map keys")
