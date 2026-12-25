import checkcalls
import std/assertions
import sersir
from named import KeyWriter, script
from packed import PackedWriter, reader

# A05 positive control: manual whole-value projection for a union.
type
  RawWord* {.union.} = object
    a*: int32
    b*: uint32

proc serialize*[S: Serializer](s: var S; x: RawWord) {.raises: SerdeFailure.} =
  serialize(s, x.b)

proc deserialize*[D: Deserializer](d: var D; t: typedesc[RawWord]): RawWord {.raises: SerdeFailure.} =
  RawWord(b: deserialize(d, uint32))

type
  WordEnvelope {.serde.} = object
    label: string
    word: RawWord

# Independent input on packed adapter.
var pInput = reader([42'u8])
let pWord = must(decode(pInput, RawWord))
assert pWord.b == 42'u32 and pWord.a == 42'i32

var pWriter = default(PackedWriter)
assert must(encode(pWriter, RawWord(a: 7'i32))) == @[7'u8]

# Independent input on named adapter inside a derived record.
var nInput = script(@["label", "word"], @[12], @["bits"])
let env = must(decode(nInput, WordEnvelope))
assert env.label == "bits" and env.word.b == 12'u32 and env.word.a == 12'i32

var nWriter = default(KeyWriter)
assert must(encode(nWriter, env)) == @["label", "word"]

# Whole-model conversion on a union projects the whole value without field traversal.
type
  ProjectedWord {.union, serde(into(projectBits), fromWire(uint32, unprojectBits)).} = object
    a: int32
    b: uint32

func projectBits(x: ProjectedWord): uint32 = x.b
func unprojectBits(bits: uint32): ProjectedWord = ProjectedWord(b: bits)

var convInput = reader([19'u8])
let convVal = must(decode(convInput, ProjectedWord))
assert convVal.b == 19'u32 and convVal.a == 19'i32
var convWriter = default(PackedWriter)
assert must(encode(convWriter, ProjectedWord(a: 19'i32))) == @[19'u8]

# Normal case object is not a union and continues to work in both directions.
type
  TaggedChoice {.serde.} = object
    case isLeft: bool
    of true: a: int
    of false: b: int

var choiceInput = reader([1'u8, 2])
let choice = must(decode(choiceInput, TaggedChoice))
assert choice.isLeft and choice.a == 2
var choiceWriter = default(PackedWriter)
assert must(encode(choiceWriter, TaggedChoice(isLeft: false, b: 5))) == @[0'u8, 5]
