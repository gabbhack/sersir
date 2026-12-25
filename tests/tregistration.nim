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
  Number[T: SomeSignedInt] = object
    n: T
  Fixed[N: static[int]] = object
    items: array[N, byte]
  Selected[T] = object
    item: T
  Outcome[T] = object
    case
    of Success: val: T
    of Failure: discard
  Alias = Outcome[int]
  Profile {.renameAll(SnakeCase).} = object
    userId: int
  Output {.serdeOptions(renameAll(SnakeCase), skipPrivate).} = object
    publicId*: int
    hidden: int
  Input {.defaultValue: 9.} = object
    x {.aliases("n").}: int

deriveSerde(Number, Fixed, Selected[int], Outcome, Profile)
deriveSerialize(Output)
deriveDeserialize(Input)
when Unmarked is Serializable[PackedWriter]: {.error: "unmarked foreign write".}
when Selected[bool] is Serializable[PackedWriter]: {.error: "unregistered specialization".}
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
type OpenRecord {.onUnknownKeys(report).} = object
  value: int

deriveDeserialize(OpenRecord)
var extra = script(@["extra", "value"], @[2, 4])
assert must(decode(extra, OpenRecord)).value == 4
assert lastKey == "OpenRecord.extra" and extra.skipped == 1

# Registration is per direction for unmarked local types; aliases reuse the owner.
type
  Split = object
    id: int
  Choice[T] = object
    value: T
  Inner[T] = object
    child: Choice[T]
  Outer[T: SomeSignedInt] = object
    item: Inner[T]
  Another = object
    id: int
  Also = Another
deriveSerialize(Split)
deriveDeserialize(Split)
deriveSerde(Choice[bool], Choice[int], Inner, Outer, Another)
roundTrip(Split(id: 5), @[5'u8])
roundTrip(Choice[bool](value: true), @[1'u8])
roundTrip(Outer[int](item: Inner[int](child: Choice[int](value: 7))), @[7'u8])
roundTrip(Also(id: 9), @[9'u8])

# Ref is part of the overload identity; ordinary aliases are not.
type
  Payload = object
    n: int
  Link = ref Payload
  Entry[T] = ref object
    n: T
  Pick[T] = ref object
    n: T
  ValueOnly = object
    n: int
  NotRegistered = ref ValueOnly

deriveSerde(Payload, Link, Entry, Pick[int], ValueOnly)
when NotRegistered is Serializable[PackedWriter]: {.error: "value registered a reference".}
when NotRegistered is Deserializable[PackedReader]: {.error: "value registered a reference".}
when Pick[bool] is Serializable[PackedWriter]: {.error: "unregistered ref specialization".}
when Pick[bool] is Deserializable[PackedReader]: {.error: "unregistered ref specialization".}
roundTrip(Payload(n: 4), @[4'u8])
roundTrip(Link(n: 5), @[5'u8])
roundTrip(Entry[int](n: 6), @[6'u8])
roundTrip(Pick[int](n: 7), @[7'u8])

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
  Both[K, V] = object
    v: V
  Narrow[V] = ref Both[int, V]
  Different = ref Both[bool, int]
deriveSerde(Narrow[int])
roundTrip(Narrow[int](v: 8), @[8'u8])
when Different is Serializable[PackedWriter]: {.error: "unrelated ref registered".}
when UnmarkedRef is Serializable[PackedWriter]: {.error: "inherited write marker".}
when UnmarkedRef is Deserializable[PackedReader]: {.error: "inherited read marker".}

# Nimony passes a specialized ref alias as `ref Val[int]`. The marker
# registers Val[int] itself, not this reference or a sibling specialization.
type
  Val[T] {.serde.} = object
    id: T
  ValLink[T] = ref Val[T]

deriveSerde(ValLink[int])
deriveDeserialize(ValLink[bool])
roundTrip(Val[int](id: 4), @[4'u8])
roundTrip(ValLink[int](id: 5), @[5'u8])
var linkInput = reader([1'u8])
try:
  let item = decode(linkInput, ValLink[bool])
  assert item.id
except SerdeFailure as failure: panic diagnostic(failure).message
when ValLink[bool] is Serializable[PackedWriter]: {.error: "read-only reference registered for writing".}
when ValLink[byte] is Deserializable[PackedReader]: {.error: "unregistered reference accepted".}

# Import the explicit family registration; the witness is specialized here.
from handlers import ExplicitParam, GenericOffset, serialize, deserialize
roundTrip(ExplicitParam[GenericOffset[int]](n: 9), @[10'u8])

# Aliases use the target's layout. A ref object owns its own layout,
# even when registered as one concrete specialization.
type
  NumberBox[T] {.transparent.} = object
    value: T
  NumberAlias[T] = NumberBox[T]
  Scalar {.transparent.} = object
    value: int
  ScalarLink = ref Scalar
  Value {.transparent.} = object
    value: int
  ValueLink = ref Value
  ScalarRef[T] {.transparent.} = ref object
    value: T

template ssRegister(op: static[string]; t: typedesc[ScalarLink]; head: string) = {.error: "attached registration".}
deriveSerde(ScalarLink)
deriveSerde(ScalarRef[int], ref Value, NumberBox[int])
var scalarKeys, refKeys, valueKeys, aliasKeys: KeyWriter
assert must(encode(aliasKeys, NumberBox[int](value: 1))).len == 0
var aliasInput = script(@[], @[1])
assert must(decode(aliasInput, NumberAlias[int])).value == 1
assert must(encode(scalarKeys, ScalarLink(value: 2))).len == 0
assert must(encode(refKeys, ScalarRef[int](value: 3))).len == 0
var scalarInput = script(@[], @[2])
assert must(decode(scalarInput, ScalarLink)).value == 2
assert must(encode(valueKeys, ValueLink(value: 4))).len == 0
