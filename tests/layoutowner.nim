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
  Number* {.serde(transparent).} = object
    n* {.serializeWith(put), deserializeWith(get).}: int
    cache* {.skipped, defaultValue: preset[9]().}: int
  Head*[N: static[int]] {.serde(renameAll(SnakeCase)).} = object of RootObj
    userId* {.aliases("old", SnakeCase), deserWith(Shift).}: int
    count* {.defaultValue: preset[N](), skipSerializeIf(omit).}: int
  Detail*[N: static[int]] {.serde(defaultValue(N)).} = object of Head[N]
    local {.included.}: int
    number* {.defaultValue.}: Number
  Nested*[T] {.serde.} = object
    detail* {.flatten.}: Detail[7]
    token*: T
  Envelope*[T] {.serde(denyUnknownFields, renameAll(KebabCase)).} = object
    rowId*: int
    nested {.flatten, included.}: Nested[T]

proc serialize*[S: Serializer](t: typedesc[Shift]; v: int; s: var S) {.raises: SerdeFailure.} = put(v, s)
proc deserialize*[D: Deserializer](t: typedesc[Shift]; d: var D): int {.raises: SerdeFailure.} = get(d)
func valid*[T](e: Envelope[T]; n: int): bool =
  let d = e.nested.detail
  result = e.rowId == 1 and d.userId == 2 and d.number.n == 3 and d.number.cache == 9 and
    d.local == 7 and d.count == n and int(e.nested.token) == 5
