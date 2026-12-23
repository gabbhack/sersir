## Import `sersir/maps` alongside `sersir` for `std/tables.Table[K,V]`.
## String keys prefer named records. All other keys require native map
## support; they are never converted to strings. Missing capabilities raise
## `unsupportedValue`.
import std/tables
import sersir/[protocol, codecs]
include dispatch

# Iteration over Table is library-owned. Only protocol operations and
# ordinary key/value codecs need caller lookup.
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
  ## Write one pair per entry. Table iteration order is not canonical.
  when K is string:
    when compiles(s.namedFields()):
      closed(writeNamed[S, T])(s, x)
      return
  when S is MapSerializer: closed(writeMap[S, K, T])(s, x)
  else: reject(unsupportedValue, "format cannot encode these map keys")

proc readNamed[D: Deserializer; T: Deserializable[D]](
    d: var D): Table[string, T] {.untyped, raises: SerdeFailure.} =
  from std/tables import nil
  result = tables.initTable[string, T]()
  d.openRecord()
  while true:
    case d.nextField(tables.len(result), 0)
    of NoField(): break
    of ByName(name):
      atPath(name):
        if tables.contains(result, name): reject(duplicateField, "duplicate key")
        tables.`[]=`(result, name, deserialize(d, T))
    of ByIndex(i): reject(invalidValue, "expected a named field")
  d.closeRecord()

proc readKey[D: Deserializer; K: Keyable and Deserializable[D]; T](
    d: var D; table: Table[K, T]): K {.untyped, raises: SerdeFailure.} =
  from std/tables import nil
  atPath("key"):
    result = deserialize(d, K)
    if tables.contains(table, result): reject(duplicateField, "duplicate key")

proc readMap[D: MapDeserializer; K: Keyable and Deserializable[D]; T: Deserializable[D]](
    d: var D): Table[K, T] {.untyped, raises: SerdeFailure.} =
  from std/system import nil
  from std/tables import nil
  result = tables.initTable[K, T]()
  let count = d.openMap()
  var i = 0
  while d.nextKey(i, count):
    atPath(system.`$`(i)):
      let key = closed(readKey[D, K, T])(d, result)
      atPath("value"):
        d.nextValue(i)
        tables.`[]=`(result, key, deserialize(d, T))
    system.inc i
  d.closeMap()

proc deserialize*[D: Deserializer; K: Keyable and Deserializable[D]; T: Deserializable[D]](
    d: var D; t: typedesc[Table[K, T]]): Table[K, T] {.untyped, raises: SerdeFailure.} =
  ## Reject duplicate keys before decoding the repeated value.
  ## Named paths use the actual key. Native map paths use `/i/key` and
  ## `/i/value`, where `i` is the zero-based pair index.
  when K is string:
    when compiles(d.namedFields()): return closed(readNamed[D, T])(d)
  when D is MapDeserializer: result = closed(readMap[D, K, T])(d)
  else: reject(unsupportedValue, "format cannot decode these map keys")
