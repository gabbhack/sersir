## Import `sersir/maps` alongside `sersir` for `std/tables.Table[K,V]`.
## String keys prefer named records. All other keys require native map
## support; they are never converted to strings. Missing capabilities raise
## `unsupportedValue`.
{.feature: "staticContracts".}
import std/tables
import sersir/[protocol, codecs]
from sersir/fields import checkWriteMode, checkReadMode

# Checked generics check both branches even when only Serializer/Deserializer
# is known. Supply private defaults for that check and dispatch to the exact
# subconcept overload once the adapter is concrete.
proc noMap() {.noreturn, raises: SerdeFailure.} =
  reject(unsupportedValue, "format cannot handle maps")

proc beginMap[S: Serializer](s: var S; n: int) {.raises: SerdeFailure.} = noMap()
proc writeKey[S: Serializer](s: var S; i: PairPosition) {.raises: SerdeFailure.} = noMap()
proc writeValue[S: Serializer](s: var S; i: PairPosition) {.raises: SerdeFailure.} = noMap()
proc endMap[S: Serializer](s: var S) {.raises: SerdeFailure.} = noMap()
proc openMap[D: Deserializer](d: var D): ContainerSize {.raises: SerdeFailure.} = noMap()
proc nextKey[D: Deserializer](d: var D; i: PairPosition; n: ContainerSize): bool {.raises: SerdeFailure.} = noMap()
proc nextValue[D: Deserializer](d: var D; i: PairPosition) {.raises: SerdeFailure.} = noMap()
proc closeMap[D: Deserializer](d: var D) {.raises: SerdeFailure.} = noMap()
proc nextField[D: Deserializer](d: var D; index: RecordPosition; count: int): NamedField {.raises: SerdeFailure.} =
  noMap()

proc serialize*[S: Serializer; K: Keyable and Serializable[S]; T: Serializable[S]](
    s: var S; x: Table[K, T]) {.raises: SerdeFailure.} =
  ## String keys prefer records. Iteration order is not canonical.
  checkWriteMode(S)
  when K is string and S is NamedSerializer:
    s.beginRecord(x.len)
    var i = 0
    for key, value in x.pairs:
      let name = string(key)
      atPath(name):
        s.writeField(RecordPosition(i), name)
        serialize(s, value)
      inc i
    s.endRecord()
  elif S is MapSerializer:
    s.beginMap(x.len)
    var i = 0
    for key, value in x.pairs:
      atPath($i):
        atPath("key"):
          s.writeKey(PairPosition(i))
          serialize(s, key)
        atPath("value"):
          s.writeValue(PairPosition(i))
          serialize(s, value)
      inc i
    s.endMap()
  else: noMap()

# Keep lookup and insertion bound to std/tables while the element codec stays
# open. Even tables.`[]=`[K, T](...) admits model overloads at instantiation.
template tableLookup[K: Keyable; T](inst: typed; args: (Table[K, T], K)): bool {.plugin: "plugin/stdops".}
template tableStore[K: Keyable; T](inst: typed; args: (Table[K, T], K, T)) {.plugin: "plugin/stdops".}

proc deserialize*[D: Deserializer; K: Keyable and Deserializable[D]; T: Deserializable[D]](
    d: var D; t: typedesc[Table[K, T]]): Table[K, T] {.raises: SerdeFailure.} =
  ## Reject duplicate keys before decoding the repeated value.
  checkReadMode(D)
  when K is string and D is NamedDeserializer:
    result = tables.initTable[K, T]()
    d.openRecord()
    while true:
      case d.nextField(RecordPosition(tables.len(result)), 0)
      of NameEnd(): break
      of ByName(name):
        atPath(name):
          let key = K(name)
          if tableLookup((D, ), (result, key)): reject(duplicateField, "duplicate key")
          tableStore((D, ), (result, key, deserialize(d, T)))
    d.closeRecord()
  elif D is MapDeserializer:
    result = tables.initTable[K, T]()
    let count = d.openMap()
    var i = 0
    while d.nextKey(PairPosition(i), count):
      atPath(system.`$`(i)):
        var key: K
        atPath("key"):
          key = deserialize(d, K)
          if tableLookup((D, ), (result, key)): reject(duplicateField, "duplicate key")
        atPath("value"):
          d.nextValue(PairPosition(i))
          tableStore((D, ), (result, key, deserialize(d, T)))
      system.inc i
    d.closeMap()
  else: noMap()
