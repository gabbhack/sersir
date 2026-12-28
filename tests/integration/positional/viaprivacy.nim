## R2 cross-format integration: via(W) with explicit owner policies (skipPrivate,
## skipped, included) on both fields and whole models across JSON, MessagePack, and Postcard.
import std/assertions
import checkcalls
import sersir, sersir_json, sersir_msgpack, sersir_postcard

type
  HiddenSkipPrivate {.serde(skipPrivate).} = object
    id*: int
    cache: int
  HiddenSkipped {.serde.} = object
    id*: int
    cache {.skipped, defaultValue: 19.}: int
  HiddenIncluded {.serde.} = object
    id*: int
    cache {.included.}: int

  FieldSkipEnv* {.serde.} = object
    data* {.via(HiddenSkipPrivate).}: int
  WholeSkippedEnv* {.serde(via(HiddenSkipped)).} = object
    data*: int
  FieldIncludedEnv* {.serde.} = object
    data* {.via(HiddenIncluded).}: int

func toWire(x: int; w: typedesc[HiddenSkipPrivate]): HiddenSkipPrivate = HiddenSkipPrivate(id: x, cache: 9)
func fromWire(x: HiddenSkipPrivate; t: typedesc[int]): int = x.id

func toWire(x: WholeSkippedEnv; w: typedesc[HiddenSkipped]): HiddenSkipped = HiddenSkipped(id: x.data, cache: 9)
func fromWire(x: HiddenSkipped; t: typedesc[WholeSkippedEnv]): WholeSkippedEnv = WholeSkippedEnv(data: x.id + x.cache)

func toWire(x: int; w: typedesc[HiddenIncluded]): HiddenIncluded = HiddenIncluded(id: x, cache: 9)
func fromWire(x: HiddenIncluded; t: typedesc[int]): int = x.id + x.cache

block crossFormatSkipPrivate:
  let x = FieldSkipEnv(data: 1)
  assert must(toJson(x)) == """{"data":{"id":1}}"""
  assert must(fromJson("""{"data":{"id":1,"cache":99}}""", FieldSkipEnv)).data == 1
  let mp = must(toMsgPack(x))
  assert must(fromMsgPack(mp, FieldSkipEnv)).data == 1
  let pc = must(toPostcard(x))
  assert must(fromPostcard(pc, FieldSkipEnv)).data == 1

block crossFormatSkipped:
  let x = WholeSkippedEnv(data: 1)
  assert must(toJson(x)) == """{"id":1}"""
  assert must(fromJson("""{"id":1,"cache":99}""", WholeSkippedEnv)).data == 20
  let mp = must(toMsgPack(x))
  assert must(fromMsgPack(mp, WholeSkippedEnv)).data == 20
  let pc = must(toPostcard(x))
  assert must(fromPostcard(pc, WholeSkippedEnv)).data == 20

block crossFormatIncluded:
  let x = FieldIncludedEnv(data: 1)
  assert must(toJson(x)) == """{"data":{"id":1,"cache":9}}"""
  assert must(fromJson("""{"data":{"id":1,"cache":9}}""", FieldIncludedEnv)).data == 10
  let mp = must(toMsgPack(x))
  assert must(fromMsgPack(mp, FieldIncludedEnv)).data == 10
  let pc = must(toPostcard(x))
  assert must(fromPostcard(pc, FieldIncludedEnv)).data == 10
