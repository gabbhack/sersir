import checkcalls
import std/assertions
import sersir, named, packed
from markedmodels import UserIn, BoxOut, BoxIn, Request, Response, make, Local, Base, first, Unmarked, PublicChild
from markedmodels import Custom
from otherpragma import ForeignMarker, ForeignAlias, ForeignField, ForeignFieldAlias

type Other = object
  id: int
when Other is Serializable[PackedWriter]: {.error: "unmarked write".}
when Other is Deserializable[PackedReader]: {.error: "unmarked read".}
when Response is Deserializable[PackedReader]: {.error: "write-only type accepted for reading".}
when Request is Serializable[PackedWriter]: {.error: "read-only type accepted for writing".}

# Only pragmas defined by Sersir can opt a model in or change a wire name.
when ForeignMarker is Serializable[PackedWriter]: {.error: "foreign write".}
when ForeignMarker is Deserializable[PackedReader]: {.error: "foreign read".}
when ForeignAlias is Serializable[PackedWriter]: {.error: "foreign alias write".}
when ForeignAlias is Deserializable[PackedReader]: {.error: "foreign alias read".}
var unrelated: KeyWriter
assert must(encode(unrelated, ForeignField(value: 6))) == @["value"]
var unrelatedAlias: KeyWriter
assert must(encode(unrelatedAlias, ForeignFieldAlias(value: 6))) == @["value"]

var keys: KeyWriter
assert must(encode(keys, make())) == @["user_id", "n"]
var fields = script(@["password", "user_id"], @[42, 7])
let user = must(decode(fields, UserIn))
assert user.userId == 7 and user.visits == 3 and user.password == 42

var w: PackedWriter
let bytes = must(encode(w, BoxOut[Response](item: Response(id: 5, token: "secret"))))
assert bytes == @[5'u8]
var d = reader(bytes)
assert must(decode(d, BoxIn[Request])).item.id == 5

# A type-only import must not require exporting the fields of a registered type.
var localReader = reader(@[3'u8])
let local = must(decode(localReader, Local))
var localWriter: PackedWriter
assert must(encode(localWriter, local)) == @[3'u8]

var inheritedReader = reader(@[1'u8, 2])
let inherited = must(decode(inheritedReader, PublicChild))
var inheritedWriter: PackedWriter
assert must(encode(inheritedWriter, inherited)) == @[1'u8, 2]

type Child {.serde.} = object of Base[int]
  last: int
var childReader = reader(@[4'u8, 8])
let child = must(decode(childReader, Child))
assert first(child) == 4 and child.last == 8
var childWriter: PackedWriter
assert must(encode(childWriter, child)) == @[4'u8, 8]

type
  Number[T: SomeSignedInt] {.serde.} = object
    n: T
  Fixed[N: static[int]] {.serde.} = object
    items: array[N, byte]
  Selected[T] {.serde.} = object
    item: T
  Outcome[T] {.serde.} = object
    case
    of Success: val: T
    of Failure: discard
  Alias = Outcome[int]
  Profile {.serde(renameAll(SnakeCase)).} = object
    userId: int
  Output {.serialize(renameAll(SnakeCase), skipPrivate).} = object
    publicId*: int
    hidden: int
  Input {.deserialize(defaultValue(9)).} = object
    x {.aliases("n").}: int

when Unmarked is Serializable[PackedWriter]: {.error: "unmarked foreign write".}
when Output is Deserializable[PackedReader]: {.error: "write-only registration".}
when Input is Serializable[PackedWriter]: {.error: "read-only registration".}

var namedOut: KeyWriter
assert must(encode(namedOut, Output(publicId: 6, hidden: 7))) == @["public_id"]
var namedProfile: KeyWriter
assert must(encode(namedProfile, Profile(userId: 7))) == @["user_id"]
var profileIn = script(@["user_id"], @[7])
assert must(decode(profileIn, Profile)).userId == 7
var namedIn = script(@["n"], @[6])
assert must(decode(namedIn, Input)).x == 6
var missing = script(@[], @[])
assert must(decode(missing, Input)).x == 9

template roundTrip(value, wire: untyped) {.untyped.} =
  block:
    var writer = default(PackedWriter)
    let bytes = must(encode(writer, value))
    assert bytes == wire
    var input = reader(bytes)
    try:
      let item = decode(input, typeof(value))
      var again = default(PackedWriter)
      assert must(encode(again, item)) == wire
    except SerdeFailure as failure: panic diagnostic(failure).message

roundTrip(Number[int8](n: 7), @[7'u8])
roundTrip(Fixed[2](items: [5'u8, 8]), @[2'u8, 5, 8])
roundTrip(Selected[int](item: 5), @[5'u8])
roundTrip(Alias.Success(val: 2), @[0'u8, 2])
roundTrip(Custom(id: 5), @[6'u8])

# Direction markers carry options without competing with codec calls.
type
  Summary {.serialize(renameAll(SnakeCase)).} = object
    entryId: int
  Incoming {.deserialize(defaultValue(11)).} = object
    count: int

var summaryWriter: KeyWriter
assert must(encode(summaryWriter, Summary(entryId: 7))) == @["entry_id"]
var emptyInput = script(@[], @[])
assert must(decode(emptyInput, Incoming)).count == 11

# Notify the callback before skipping the unknown value.
var lastKey {.threadvar.}: string
proc report(model, key: string) = lastKey = model & "." & key
type OpenRecord {.deserialize(onUnknownKeys(report)).} = object
  value: int

var extra = script(@["extra", "value"], @[2, 4])
assert must(decode(extra, OpenRecord)).value == 4
assert lastKey == "OpenRecord.extra" and extra.skipped == 1

# Aliases reuse the owner marker; generic families cover every specialization.
type
  Choice[T] {.serde.} = object
    value: T
  Inner[T] {.serde.} = object
    child: Choice[T]
  Outer[T: SomeSignedInt] {.serde.} = object
    item: Inner[T]
  Another {.serde.} = object
    id: int
  Also = Another
roundTrip(Choice[bool](value: true), @[1'u8])
roundTrip(Outer[int](item: Inner[int](child: Choice[int](value: 7))), @[7'u8])
roundTrip(Also(id: 9), @[9'u8])

# Ref is part of the nominal type identity; ordinary aliases are not.
type
  Payload {.serde.} = object
    n: int
  Entry[T] {.serde.} = ref object
    n: T
  ValueOnly {.serde.} = object
    n: int
  NotRegistered = ref ValueOnly

when NotRegistered is Serializable[PackedWriter]: {.error: "value registered a reference".}
when NotRegistered is Deserializable[PackedReader]: {.error: "value registered a reference".}
roundTrip(Payload(n: 4), @[4'u8])
roundTrip(Entry[int](n: 6), @[6'u8])

# Owner-marked writers can omit private fields with explicit skip policies.
from markedmodels import PublicOnly, PublicWrite, Excluded
var visible, writeOnly, skippedField: KeyWriter
assert must(encode(visible, PublicOnly(id: 1))) == @["id"]
assert must(encode(writeOnly, PublicWrite(id: 2))) == @["id"]
assert must(encode(skippedField, Excluded(id: 3))) == @["id"]

type
  Marked {.serde.} = object
    n: int
  UnmarkedRef = ref Marked
when UnmarkedRef is Serializable[PackedWriter]: {.error: "inherited write marker".}
when UnmarkedRef is Deserializable[PackedReader]: {.error: "inherited read marker".}

# Import the owner-marked generic family; the witness is specialized here.
from handlers import ExplicitParam, GenericOffset
roundTrip(ExplicitParam[GenericOffset[int]](n: 9), @[10'u8])

# Aliases use the target's layout. A ref object owns its own layout.
type
  NumberBox[T] {.serde(transparent).} = object
    value: T
  NumberAlias[T] = NumberBox[T]
  ScalarRef[T] {.serde(transparent).} = ref object
    value: T

var refKeys, aliasKeys: KeyWriter
assert must(encode(aliasKeys, NumberBox[int](value: 1))).len == 0
var aliasInput = script(@[], @[1])
assert must(decode(aliasInput, NumberAlias[int])).value == 1
assert must(encode(refKeys, ScalarRef[int](value: 3))).len == 0
