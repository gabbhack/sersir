## Dynamic tables. Object fields are names; map keys are values.
import std/tables
import sersir/[protocol, codecs]

proc serialize*[S: Serializer; K: Keyable and Serializable[S]; T: Serializable[S]](
    s: var S; x: Table[K, T]) {.untyped, raises: SerdeFailure.} =
  when K is string and compiles(s.namedFields()):
    s.beginRecord(x.len)
    var i = 0
    for name, value in x.pairs:
      atPath(name):
        s.writeField(i, name)
        serialize(s, value)
      inc i
    s.endRecord()
  elif S is MapSerializer:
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
  else: reject(unsupportedValue, "format cannot encode these map keys")

proc readKey[D: Deserializer; K: Keyable and Deserializable[D]; T](
    d: var D; table: Table[K, T]): K {.untyped, raises: SerdeFailure.} =
  atPath("key"):
    result = deserialize(d, K)
    if table.hasKey(result): reject(duplicateField, "duplicate key")

proc deserialize*[D: Deserializer; K: Keyable and Deserializable[D]; T: Deserializable[D]](
    d: var D; t: typedesc[Table[K, T]]): Table[K, T] {.untyped, raises: SerdeFailure.} =
  when K is string and compiles(d.namedFields()):
    result = initTable[K, T]()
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
  elif D is MapDeserializer:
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
  else: reject(unsupportedValue, "format cannot decode these map keys")
