## Supplying the element type explicitly must not select array framing.
import sersir, sersir_json, sersir_msgpack, checkcalls, std/assertions

type Items[T] = object
  data: seq[T]

proc serialize*[S: Serializer; T: Serializable[S]](s: var S; x: Items[T]) {.raises: SerdeFailure.} =
  serialize[S, T](s, x.data)

proc deserialize*[D: Deserializer; T: Deserializable[D]](d: var D; t: typedesc[Items[T]]): Items[
    T] {.raises: SerdeFailure.} =
  result = Items[T](data: deserialize[D, T](d, seq[T]))

let bytes = Items[byte](data: @[42'u8])
let binary = @[0xc4'u8, 1, 42]
assert must(toMsgPack(bytes)) == binary
assert must(fromMsgPack(binary, Items[byte])).data == bytes.data
assert must(toMsgPack(Items[byte](data: @[]))) == @[0xc4'u8, 0]
assert must(fromMsgPack([0xc4'u8, 0], Items[byte])).data.len == 0
assert must(toMsgPack([42'u8])) == @[0x91'u8, 42]
assert must(toMsgPack(Items[int](data: @[42]))) == @[0x91'u8, 42]
assert must(toJson(bytes)) == "[42]"
assert must(fromJson("[42]", Items[byte])).data == bytes.data
