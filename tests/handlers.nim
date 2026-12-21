import sersir

proc writeId*[S: Serializer](v: int; s: var S) {.raises: SerdeFailure.} = serialize(s, v + 1)
proc readId*[D: Deserializer](d: var D): int {.raises: SerdeFailure.} = deserialize(d, int) - 1
func omitted*(n: int): bool = n == 0
func init*[T](): T = T(7)
func fallback*(): int = 8
proc report*(name, key: string) {.raises: SerdeFailure.} = reject(unknownField, name & key)
type Offset* = object
proc serialize*[S: Serializer](c: typedesc[Offset]; v: int; s: var S) {.raises: SerdeFailure.} = writeId(v, s)
proc deserialize*[D: Deserializer](c: typedesc[Offset]; d: var D): int {.raises: SerdeFailure.} = readId(d)

type
  Row*[T] {.serde(onUnknownKeys(report)).} = object
    id* {.serializeWith(writeId), deserializeWith(readId).}: T
    other* {.deserWith(Offset).}: int
    count* {.defaultValue(init), skipSerializeIf(omitted).}: int
    value* {.defaultValue(fallback()).}: int
  Pair* = object
    id* {.serializeWith(writeId), deserializeWith(readId).}: int
    other* {.deserWith(Offset).}: int
deriveSerde(Pair)

proc secret[S: Serializer](v: int; s: var S) {.raises: SerdeFailure.} = serialize(s, v + 2)
type Hidden* {.serde.} = object
  id* {.serializeWith(secret).}: int

# The spelling of a name must not change its binding.
type
  Quoted* {.serde(onUnknownKeys(`report`)).} = object
    id* {.serializeWith(`writeId`), deserializeWith(`readId`).}: int
    other* {.deserWith(`Offset`).}: int
    count* {.defaultValue(`init`), skipSerializeIf(`omitted`).}: int
    value* {.defaultValue(`fallback`()).}: int
  PrivatePredicate* {.serde.} = object
    token* {.skipSerializeIf(`omit`).}: string

func omit(token: string): bool = true
