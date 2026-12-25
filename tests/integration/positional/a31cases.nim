## Exact §27 A31 cross-format verification: JSON, MessagePack hex, Postcard hex
## for two flattened explicit bool-case children across all 4 combinations +
## payload-before-tag, inactive field, wrong width, and truncated input.
import std/assertions
import sersir, sersir_json, sersir_msgpack, sersir_postcard, checkcalls

type
  First {.serde(flattenable).} = object
    case flagA: bool
    of true: a: int
    else: discard
  Second {.serde(flattenable).} = object
    case flagB: bool
    of true: b: string
    else: discard
  Row {.serde.} = object
    first {.flatten.}: First
    second {.flatten.}: Second

proc checkCombo(row: Row; json: string; mp, post: openArray[byte]) =
  assert must(toJson(row)) == json
  assert must(toMsgPack(row)) == @mp
  assert must(toPostcard(row)) == @post

  let fromJ = must(fromJson(json, Row))
  assert must(toPostcard(fromJ)) == @post
  let fromM = must(fromMsgPack(mp, Row))
  assert must(toJson(fromM)) == json
  let fromP = must(fromPostcard(post, Row))
  assert must(toJson(fromP)) == json

# Exact §27 table — all 4 combinations!
checkCombo(
  Row(first: First(flagA: false), second: Second(flagB: false)),
  """{"flagA":false,"flagB":false}""",
  [0x82'u8, 0xa5, 0x66, 0x6c, 0x61, 0x67, 0x41, 0xc2, 0xa5, 0x66, 0x6c, 0x61, 0x67, 0x42, 0xc2],
  [0x00'u8, 0x00, 0x00]
)

checkCombo(
  Row(first: First(flagA: true, a: 42), second: Second(flagB: false)),
  """{"flagA":true,"a":42,"flagB":false}""",
  [0x83'u8, 0xa5, 0x66, 0x6c, 0x61, 0x67, 0x41, 0xc3, 0xa1, 0x61, 0x2a,
   0xa5, 0x66, 0x6c, 0x61, 0x67, 0x42, 0xc2],
  [0x01'u8, 0x00, 0x01, 0x54]
)

checkCombo(
  Row(first: First(flagA: false), second: Second(flagB: true, b: "x")),
  """{"flagA":false,"flagB":true,"b":"x"}""",
  [0x83'u8, 0xa5, 0x66, 0x6c, 0x61, 0x67, 0x41, 0xc2,
   0xa5, 0x66, 0x6c, 0x61, 0x67, 0x42, 0xc3, 0xa1, 0x62, 0xa1, 0x78],
  [0x00'u8, 0x01, 0x01, 0x01, 0x78]
)

checkCombo(
  Row(first: First(flagA: true, a: 42), second: Second(flagB: true, b: "x")),
  """{"flagA":true,"a":42,"flagB":true,"b":"x"}""",
  [0x84'u8, 0xa5, 0x66, 0x6c, 0x61, 0x67, 0x41, 0xc3, 0xa1, 0x61, 0x2a,
   0xa5, 0x66, 0x6c, 0x61, 0x67, 0x42, 0xc3, 0xa1, 0x62, 0xa1, 0x78],
  [0x01'u8, 0x01, 0x02, 0x54, 0x01, 0x78]
)

# Payload before tag: `a` before `flagA` -> success
let reordered = must(fromJson("""{"a":42,"flagA":true,"b":"x","flagB":true}""", Row))
assert reordered.first.flagA and reordered.first.a == 42 and reordered.second.flagB and reordered.second.b == "x"

# Inactive `a` when `flagA: false` -> invalidValue /a
let inactive = rejected(fromJson("""{"flagA":false,"a":42,"flagB":false}""", Row))
assert inactive.kind == invalidValue and inactive.path == "/a"

# Wrong positional width (claims 2 fields when flagA=true, flagB=false needs 1) -> invalidValue
let badWidth = rejected(fromPostcard([0x01'u8, 0x00, 0x02, 0x54, 0x00], Row))
assert badWidth.kind == invalidValue

# Truncated last value in Postcard -> invalidSyntax without out-of-bounds read
let trunc = rejected(fromPostcard([0x01'u8, 0x01, 0x02, 0x54, 0x01], Row))
assert trunc.kind == invalidSyntax
