## The client imports only the model types and registers the generic row.
import sersir

template external() {.pragma.}
type ShiftCodec* = object
proc serialize*[S: Serializer](s: var S; v: int; c: typedesc[ShiftCodec]) {.raises: SerdeFailure.} = serialize(s, v - 1)
proc deserialize*[D: Deserializer](d: var D; t: typedesc[int]; c: typedesc[ShiftCodec]): int {.raises: SerdeFailure.} =
  deserialize(d, int) + 1

type
  Header*[T] {.serde.} = object of RootObj
    when T is bool:
      secret* {.skipped, renamed("reserved").}: int
    elif T is int:
      token* {.renamed("pin"), skipped.}: T
    else:
      number* {.aliases("old"), defaultValue: 9.}: int
  Derived*[T] {.flattenable.} = object of Header[T]
    count*: int
  Row*[T] {.serde.} = object
    when T is int:
      header* {.external, flatten.}: Derived[T]
    else:
      details* {.flatten, external.}: Derived[T]
  Wrapper*[T] {.serde(transparent).} = object
    when T is int:
      value*: T
      cache* {.skipped, defaultValue: 7.}: int
    else:
      plain*: T
  Shifted*[T] {.serde.} = object
    when T is int:
      value* {.with(ShiftCodec).}: T
      cache* {.skipped, defaultValue: 7.}: int
    else:
      plain*: T
