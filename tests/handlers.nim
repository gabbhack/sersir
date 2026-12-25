import sersir

func omitted*(n: int): bool = n == 0
func init*[T](): T = T(7)
func fallback*(): int = 8
proc report*(key: string) {.raises: SerdeFailure.} = reject(unknownField, "owner:" & key)
type Offset* = object
type GenericOffset*[T] = object
proc serialize*[S: Serializer](s: var S; v: int; c: typedesc[Offset]) {.raises: SerdeFailure.} = serialize(s, v + 1)
proc deserialize*[D: Deserializer](d: var D; t: typedesc[int]; c: typedesc[Offset]): int {.raises: SerdeFailure.} =
  deserialize(d, int) - 1
proc serialize*[T; S: Serializer](s: var S; v: int; c: typedesc[GenericOffset[T]]) {.raises: SerdeFailure.} =
  serialize(s, v + 1)
proc deserialize*[T; D: Deserializer](d: var D; t: typedesc[int]; c: typedesc[GenericOffset[
    T]]): int {.raises: SerdeFailure.} =
  deserialize(d, int) - 1

type
  Row*[T] {.serde(onUnknownKeys(report)).} = object
    id* {.with(Offset).}: T
    other* {.with(Offset).}: int
    count* {.defaultWith(init[int]).}: int
    value* {.defaultWith(fallback).}: int
  RowOut*[T] {.serialize.} = object
    id* {.with(Offset).}: T
    other* {.with(Offset).}: int
    count* {.skipSerializeIf(omitted).}: int
    value*: int
  Parametric*[C] {.serde.} = object of RootObj
    n* {.with(C).}: int
  ExplicitParam*[C] {.serde.} = object
    n* {.with(C).}: int
  Pair* {.serde.} = object
    id* {.with(Offset).}: int
    other* {.with(Offset).}: int

type SecretCodec = object
proc serialize[S: Serializer](s: var S; v: int; c: typedesc[SecretCodec]) {.raises: SerdeFailure.} = serialize(s, v + 2)
type Hidden* {.serialize.} = object
  id* {.with(SecretCodec).}: int

# The spelling of a name must not change its binding.
type
  Quoted* {.serde(onUnknownKeys(`report`)).} = object
    id* {.with(`Offset`).}: int
    other* {.with(`Offset`).}: int
    count* {.defaultWith(`init`[int]).}: int
    value* {.defaultWith(`fallback`).}: int
  QuotedOut* {.serialize.} = object
    id* {.with(`Offset`).}: int
    other* {.with(`Offset`).}: int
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
