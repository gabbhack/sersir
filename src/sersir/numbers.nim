## Numeric codecs are available through `sersir` and `sersir/core`.
## Conversions check ranges and raise `outOfRange` rather than wrapping.
{.feature: "staticContracts".}
import sersir/protocol

proc serialize*[S: Serializer; I: SomeSignedInt](s: var S; x: I) {.raises: SerdeFailure.} =
  ## Write a signed integer through the required `int64` operation.
  s.writeInt(int64(x))

proc deserialize*[D: Deserializer; I: SomeSignedInt](d: var D; t: typedesc[I]): I {.raises: SerdeFailure.} =
  ## Check the signed wire value against the destination range.
  let n = d.readInt()
  if n < int64(low(I)) or n > int64(high(I)):
    reject(outOfRange, "integer outside destination range")
  result = I(n)

# Keep the defaults private and overload the adapter operations, not serialize.
# A checked caller constrained only by Serializer must still get native uints
# when its concrete adapter supplies them.
proc writeUInt[S: Serializer](s: var S; n: uint64) {.inline, raises: SerdeFailure.} =
  if n > uint64(high(int64)): reject(outOfRange, "integer outside signed wire range")
  s.writeInt(int64(n))

func unsignedValue[I: SomeUnsignedInt](n: uint64; t: typedesc[I]): I {.inline, raises: SerdeFailure.} =
  if n < uint64(low(I)) or n > uint64(high(I)):
    reject(outOfRange, "integer outside destination range")
  result = I(n)

proc readUInt[D: Deserializer](d: var D): uint64 {.inline, raises: SerdeFailure.} =
  let n = d.readInt()
  if n < 0: reject(outOfRange, "integer outside destination range")
  result = uint64(n)

proc serialize*[S: Serializer; I: SomeUnsignedInt](s: var S; x: I) {.raises: SerdeFailure.} =
  ## Use `writeUInt` if available. Otherwise require a value that fits `int64`.
  s.writeUInt(uint64(x))

proc deserialize*[D: Deserializer; I: SomeUnsignedInt](d: var D; t: typedesc[I]): I {.raises: SerdeFailure.} =
  ## Use `readUInt` if available. Reject negative or overflowing values.
  result = unsignedValue(d.readUInt(), I)

func writeFloat[S: Serializer; F: SomeFloat](s: var S; x: F) {.raises: SerdeFailure.} =
  reject(unsupportedValue, "format cannot write a float")

func readFloat[D: Deserializer; F: SomeFloat](d: var D; t: typedesc[F]): F {.raises: SerdeFailure.} =
  reject(unsupportedValue, "format cannot read a float")

proc serialize*[S: Serializer; F: SomeFloat](s: var S; x: F) {.raises: SerdeFailure.} =
  ## Pass the original float width to `writeFloat` or reject with `unsupportedValue`.
  s.writeFloat(x)

proc deserialize*[D: Deserializer; F: SomeFloat](d: var D; t: typedesc[F]): F {.raises: SerdeFailure.} =
  ## Request the destination width from `readFloat`. The format sets the non-finite policy.
  result = d.readFloat(F)
