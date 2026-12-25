import sersir

proc writeId*[S: Serializer](v: int; s: var S) {.raises: SerdeFailure.} = serialize(s, v + 1)
proc readId*[D: Deserializer](d: var D): int {.raises: SerdeFailure.} = deserialize(d, int) - 1
func omitted*(n: int): bool = n == 0
func init*[T](): T = T(7)
func fallback*(): int = 8
proc report*(name, key: string) {.raises: SerdeFailure.} = reject(unknownField, name & key)
type Offset* = object
type GenericOffset*[T] = object
proc serialize*[S: Serializer](c: typedesc[Offset]; v: int; s: var S) {.raises: SerdeFailure.} = writeId(v, s)
proc deserialize*[D: Deserializer](c: typedesc[Offset]; d: var D): int {.raises: SerdeFailure.} = readId(d)
proc serialize*[T; S: Serializer](c: typedesc[GenericOffset[T]]; v: int; s: var S) {.raises: SerdeFailure.} =
  writeId(v, s)
proc deserialize*[T; D: Deserializer](c: typedesc[GenericOffset[T]]; d: var D): int {.raises: SerdeFailure.} =
  readId(d)

type
  Row*[T] {.serde(onUnknownKeys(report)).} = object
    id* {.serializeWith(writeId), deserializeWith(readId).}: T
    other* {.deserWith(Offset).}: int
    count* {.defaultWith(init[int]).}: int
    value* {.defaultWith(fallback).}: int
  RowOut*[T] {.serialize.} = object
    id* {.serializeWith(writeId).}: T
    other* {.deserWith(Offset).}: int
    count* {.skipSerializeIf(omitted).}: int
    value*: int
  Parametric*[C] {.serde.} = object of RootObj
    n* {.deserWith(C).}: int
  ExplicitParam*[C] = object
    n* {.deserWith(C).}: int
  Pair* = object
    id* {.serializeWith(writeId), deserializeWith(readId).}: int
    other* {.deserWith(Offset).}: int
deriveSerde(Pair)
deriveSerde(ExplicitParam)

proc secret[S: Serializer](v: int; s: var S) {.raises: SerdeFailure.} = serialize(s, v + 2)
type Hidden* {.serialize.} = object
  id* {.serializeWith(secret).}: int

# The spelling of a name must not change its binding.
type
  Quoted* {.serde(onUnknownKeys(`report`)).} = object
    id* {.serializeWith(`writeId`), deserializeWith(`readId`).}: int
    other* {.deserWith(`Offset`).}: int
    count* {.defaultWith(`init`[int]).}: int
    value* {.defaultWith(`fallback`).}: int
  QuotedOut* {.serialize.} = object
    id* {.serializeWith(`writeId`).}: int
    other* {.deserWith(`Offset`).}: int
    count* {.skipSerializeIf(`omitted`).}: int
    value*: int
  PrivatePredicate* {.serialize.} = object
    token* {.skipSerializeIf(`omit`).}: string

func omit(token: string): bool = true

import std/opt
func internal(): int = 12
func makeLimit*(): int = high(int)
func makeItems*(): seq[int] = newSeq[int](3)
func makeOptional*(): Opt[int] = some(3)
func makeValue*(): int = int(`fallback`() + 1)
type
  Defaults* {.serde.} = object
    limit* {.defaultWith(makeLimit).}: int
    initial* {.defaultValue.}: int
    items* {.defaultWith(makeItems).}: seq[int]
    optional* {.defaultWith(makeOptional).}: Opt[int]
    value* {.defaultWith(makeValue).}: int
  PrivateDefault* {.serde.} = object
    value* {.defaultWith(`internal`).}: int

func optionValue*(config: Defaults): int = config.optional.get(0)
