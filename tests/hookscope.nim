import sersir

template hide*[T](v: T): bool = true
func omit*[T](v: T): bool = true
func preset*[T](v: T): int = 5
template emit*[T](v: T; w: untyped) = serialize(w, 6)
template take*(r: untyped): int = deserialize(r, int) + 1
template offset*[T](r: untyped): T = T(deserialize(r, int) + 2)
template report*(model, key: untyped) = reject(unknownField, "owner:" & key)

type
  RowOut*[T] {.serialize.} = object
    a* {.skipSerializeIf(hide[T]).}: T
    b* {.skipSerializeIf(omit[T]).}: T
    c* {.serializeWith(emit[T]).}: T
    d*: int
    e*: int
    f*: int
  RowIn*[T] {.deserialize(onUnknownKeys(report)).} = object
    a*: T
    b*: T
    c*: T
    d* {.deserializeWith(take).}: int
    e* {.deserializeWith(offset[int]).}: int
    f* {.defaultValue: preset[T](default(T)).}: int
