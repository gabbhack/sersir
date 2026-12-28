import sersir

template hide*[T](v: T): bool = true
func omit*[T](v: T): bool = true
func preset*[T](): int = 5
type
  EmitCodec*[T] = object
  TakeCodec* = object
  OffsetCodec*[T] = object
proc serialize*[T; S: Serializer](w: var S; v: T; c: typedesc[EmitCodec[T]]) {.raises: SerdeFailure.} = serialize(w, 6)
proc deserialize*[D: Deserializer](r: var D; t: typedesc[int]; c: typedesc[TakeCodec]): int {.raises: SerdeFailure.} =
  deserialize(r, int) + 1
proc deserialize*[T; D: Deserializer](r: var D; t: typedesc[T]; c: typedesc[OffsetCodec[
    T]]): T {.raises: SerdeFailure.} =
  T(deserialize(r, int) + 2)
template report*(key: untyped) = reject(unknownField, "owner:" & key)

type
  RowOut*[T] {.serialize.} = object
    a* {.skipSerializeIf(hide[T]).}: T
    b* {.skipSerializeIf(omit[T]).}: T
    c* {.with(EmitCodec[T]).}: T
    d*: int
    e*: int
    f*: int
  RowIn*[T] {.deserialize(onUnknownKeys(report)).} = object
    a*: T
    b*: T
    c*: T
    d* {.with(TakeCodec).}: int
    e* {.with(OffsetCodec[int]).}: int
    f* {.defaultWith(preset[T]).}: int
