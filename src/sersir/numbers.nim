## Native numeric capabilities are optional. Never wrap on conversion.
import sersir/protocol

proc serialize*[S: Serializer; I: SomeSignedInt](s: var S; x: I) {.raises: SerdeFailure.} =
  s.writeInt(int64(x))

proc deserialize*[D: Deserializer; I: SomeSignedInt](d: var D; t: typedesc[I]): I {.raises: SerdeFailure.} =
  let n = d.readInt()
  if n < int64(low(I)) or n > int64(high(I)):
    reject(outOfRange, "integer outside destination range")
  result = I(n)

proc serialize*[S: Serializer; I: SomeUnsignedInt](s: var S; x: I) {.untyped, raises: SerdeFailure.} =
  when compiles(s.writeUInt(uint64(x))): s.writeUInt(uint64(x))
  else:
    if uint64(x) > uint64(high(int64)): reject(outOfRange, "integer outside signed wire range")
    s.writeInt(int64(x))

proc deserialize*[D: Deserializer; I: SomeUnsignedInt](d: var D; t: typedesc[I]): I {.untyped, raises: SerdeFailure.} =
  when compiles(d.readUInt()):
    let n = d.readUInt()
    if n > uint64(high(I)): reject(outOfRange, "integer outside destination range")
    result = I(n)
  else:
    let n = d.readInt()
    if n < 0 or uint64(n) > uint64(high(I)): reject(outOfRange, "integer outside destination range")
    result = I(n)

proc serialize*[S: Serializer; F: SomeFloat](s: var S; x: F) {.untyped, raises: SerdeFailure.} =
  when compiles(s.writeFloat(x)): s.writeFloat(x)
  else: reject(unsupportedValue, "format cannot write a float")

proc deserialize*[D: Deserializer; F: SomeFloat](d: var D; t: typedesc[F]): F {.untyped, raises: SerdeFailure.} =
  when compiles(d.readFloat(F)): result = d.readFloat(F)
  else: reject(unsupportedValue, "format cannot read a float")
