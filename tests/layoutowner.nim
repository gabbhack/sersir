## The client imports only the outer types, not these names or overloads.
import sersir

var calls* {.threadvar.}: int
func preset*[N: static[int]](): int = N
proc omit*(x: int): bool =
  inc calls
  result = x == 0
proc put*[S: Serializer](v: int; s: var S) {.raises: SerdeFailure.} = serialize(s, v + 1)
proc get*[D: Deserializer](d: var D): int {.raises: SerdeFailure.} = deserialize(d, int) - 1

type
  Shift* = object
  Number* {.serde(with(Shift)).} = object
    n*: int
    cache*: int
  Head*[N: static[int]] {.deserialize(renameAll(SnakeCase)).} = object of RootObj
    userId* {.aliases("old"), with(Shift).}: int
    count* {.defaultWith(preset[N]).}: int
  Detail*[N: static[int]] {.deserialize(flattenable, defaultValue(N)).} = object of Head[N]
    local {.included.}: int
    number* {.defaultValue.}: Number
  Nested*[T] {.flattenable.} = object
    detail* {.flatten.}: Detail[7]
    token*: T
  Envelope*[T] {.deserialize(denyUnknownFields, renameAll(KebabCase)).} = object
    rowId*: int
    nested {.flatten, included.}: Nested[T]
  HeadOut*[N: static[int]] {.serialize(renameAll(SnakeCase)).} = object of RootObj
    userId* {.with(Shift).}: int
    count* {.skipSerializeIf(omit).}: int
  DetailOut*[N: static[int]] {.flattenable.} = object of HeadOut[N]
    local {.included.}: int
    number*: Number
  NestedOut*[T] {.flattenable.} = object
    detail* {.flatten.}: DetailOut[7]
    token*: T
  EnvelopeOut*[T] {.serialize(renameAll(KebabCase)).} = object
    rowId*: int
    nested {.flatten, included.}: NestedOut[T]

proc serialize*[S: Serializer](s: var S; v: int; t: typedesc[Shift]) {.raises: SerdeFailure.} = put(v, s)
proc deserialize*[D: Deserializer](d: var D; target: typedesc[int]; t: typedesc[Shift]): int {.raises: SerdeFailure.} =
  get(d)
proc serialize*[S: Serializer](s: var S; v: Number; t: typedesc[Shift]) {.raises: SerdeFailure.} = put(v.n, s)
proc deserialize*[D: Deserializer](d: var D; target: typedesc[Number]; t: typedesc[
    Shift]): Number {.raises: SerdeFailure.} =
  Number(n: get(d), cache: preset[9]())
func toOut*[T](e: Envelope[T]): EnvelopeOut[T] =
  let d = e.nested.detail
  EnvelopeOut[T](rowId: e.rowId,
    nested: NestedOut[T](
      detail: DetailOut[7](userId: d.userId, count: d.count, local: d.local, number: d.number),
      token: e.nested.token))
func valid*[T](e: Envelope[T]; n: int): bool =
  let d = e.nested.detail
  result = e.rowId == 1 and d.userId == 2 and d.number.n == 3 and d.number.cache == 9 and
    d.local == 7 and d.count == n and int(e.nested.token) == 5
