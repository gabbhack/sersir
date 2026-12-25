#!/bin/sh
# Run from any directory. Point NIMONY at a specific compiler if needed.
set -eu
cd "$(dirname "$0")/.."
case "${1:-}" in
  --check-only) semantic=true ;;
  '') semantic=false ;;
  *) echo "usage: $0 [--check-only]" >&2; exit 2 ;;
esac
compiler=${NIMONY:-nimony}
# Exercise the offline evidence validators on synthetic inputs only.
if ! "$semantic"; then bench/compile/study.sh test; fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
run() { "$compiler" --silentMake --path:"$PWD/src" --path:"$PWD/tests" --nimcache:"$tmp/cache" "$@"; }
for test in tests/t*.nim tests/compiler/tnimony.nim; do
  echo "$test"
  run check "$test"
  if "$semantic"; then continue; fi
  for backend in c n; do
    run "$backend" -r "$test"
    run "$backend" -d:release -r "$test"
  done
done

# Verify the verifier even when ordinary assertions are off. Do not treat
# compiler failures, loader errors or unrelated test failures as a pass.
catchFault() {
  if run c -r -d:noAssertions "-d:$1" tests/faults.nim > "$tmp/log" 2>&1 ||
      ! grep -Fq "[Assertion Failure] sersir/$2" "$tmp/log"; then
    echo "Expected conformance failure: $1" >&2
    cat "$tmp/log" >&2
    exit 1
  fi
  echo "caught $1"
}
if "$semantic"; then
  run check tests/faults.nim
else
  catchFault sersirWrongCount 'reader/sample: invalidValue'
  catchFault ignoreTail 'reader/trailing: expected trailingData, got success'
  catchFault dropPath "reader/overflow: expected path '/0/1', got ''"
fi

# Fail only for the expected diagnostic, not for missing imports or a crash.
reject() {
  file="$tmp/$1.nim"
  cat > "$file"
  if run check "$file" > "$tmp/log" 2>&1 || ! grep -Fq "$2" "$tmp/log"; then
    echo "Expected diagnostic for $1: $2" >&2
    cat "$tmp/log" >&2
    exit 1
  fi
  echo "rejected $1"
}
reject inParam 'in(string)' <<'NIM'
proc size(x: in string): int = x.len
NIM
reject lentParam "invalid type 'lent string' for a parameter" <<'NIM'
proc size(x: lent string): int = x.len
NIM
reject requiresInit 'expected pragma' <<'NIM'
type Packet {.requiresInit.} = object
  id: int
NIM
reject bareDesc "a bare 'typedesc' parameter" <<'NIM'
type Test[T] = object
  value: T
proc test(T: typedesc): Test[(T,)] = discard
NIM
reject unconstrained 'default(T)' <<'NIM'
template run[T](): T = default(T)
discard run[int]()
NIM
# Schema checks run when the typed codec is first instantiated.
reject twoReaders 'sersir: aliases conflicts' <<'NIM'
import sersir, packed
type User {.serde.} = object
  name {.aliases("old"), renamed("new").}: string
var input = reader(@[])
discard decode(input, User)
NIM
reject twoHooks 'sersir: deserWith conflicts' <<'NIM'
import sersir, packed
type User {.serde.} = object
  name {.deserWith(Full), deserializeWith(Partial).}: string
var input = reader(@[])
discard decode(input, User)
NIM
reject collision 'sersir: duplicate read name: nick (first field: User.name; conflicting field: User.nick)' <<'NIM'
import sersir, packed
type User {.serde.} = object
  name {.aliases("nick").}: string
  nick: string
var input = reader(@[])
discard decode(input, User)
NIM
reject writeCollision 'sersir: duplicate write name' <<'NIM'
import sersir, packed
type User {.serde.} = object
  name {.renameSerialize("nick").}: string
  nick: string
var input = reader(@[])
discard decode(input, User)
NIM
reject noKeys 'sersir: untagged branch needs a stable visible key' <<'NIM'
import sersir, packed
type Invisible {.serde.} = object
  case kind {.untagged.}: bool
  of true: hidden {.skipSerializeIf(isZero).}: int
  else: discard
var input = reader(@[])
discard decode(input, Invisible)
NIM
reject hiddenTag 'sersir: cannot skip a discriminator' <<'NIM'
import sersir, packed
type Item {.serde.} = object
  case kind {.skipped.}: bool
  of true: i: int
  else: discard
var input = reader(@[])
discard decode(input, Item)
NIM
reject emptyChoices 'sersir: untagged has multiple empty branches' <<'NIM'
import sersir, packed
type Item {.serde.} = object
  case kind {.untagged.}: bool
  of true: discard
  else: discard
var input = reader(@[])
discard decode(input, Item)
NIM
reject ambiguousChoice 'sersir: untagged needs one selector per branch' <<'NIM'
import sersir, packed
type
  K = enum a, b, c
  Item {.serde.} = object
    case kind {.untagged.}: K
    of a, b: i: int
    else: discard
var input = reader(@[])
discard decode(input, Item)
NIM
reject duplicateTag 'sersir: duplicate constructor name' <<'NIM'
import sersir, packed
type Item {.serde(renameAll(SnakeCase)).} = object
  case
  of VisitNow: i: int
  of Visit_Now: j: int
var input = reader(@[])
discard decode(input, Item)
NIM
reject tagWithoutSum 'sersir: sum layout requires a native sum' <<'NIM'
import sersir, named
type Item {.serde(tag("type")).} = object
  case kind: bool
  of true: i: int
  else: discard
var input = script(@[], @[])
discard decode(input, Item)
NIM
reject explicitFirst 'sersir: put the native sum before explicit case sections' <<'NIM'
import sersir, named
type Item {.serde(untagged).} = object
  case flag: bool
  of true: i: int
  else: discard
  case
  of A: value: int
  of B: discard
var input = script(@[], @[])
discard decode(input, Item)
NIM
reject invalidTag 'sersir: tag requires a nonempty string literal' <<'NIM'
import sersir, named
type Item {.serde(tag(7)).} = object
  case
  of A: discard
var input = script(@[], @[])
discard decode(input, Item)
NIM
reject contentOnly 'sersir: content requires tag' <<'NIM'
import sersir, named
type Item {.serde(content("data")).} = object
  case
  of A: discard
var input = script(@[], @[])
discard decode(input, Item)
NIM
reject contentCollision 'sersir: tag and content require distinct keys' <<'NIM'
import sersir, named
type Item {.serde(tag("data"), content("data")).} = object
  case
  of A: discard
var input = script(@[], @[])
discard decode(input, Item)
NIM
reject conflictingTags 'sersir: untagged conflicts with tag' <<'NIM'
import sersir, named
type Item {.serde(untagged, tag("type")).} = object
  case
  of A: discard
var input = script(@[], @[])
discard decode(input, Item)
NIM
reject tagAlias 'sersir: internal tag conflicts with field' <<'NIM'
import sersir, named
type
  Header = object
    value {.aliases("type").}: string
  Item {.serde(tag("type")).} = object
    case
    of A: header {.flatten.}: Header
var input = script(@[], @[])
discard decode(input, Item)
NIM
reject untaggedCollision 'sersir: duplicate read name' <<'NIM'
import sersir, named
type Item {.serde(untagged).} = object
  case
  of A: i {.aliases("j").}: int
  of B: j: string
var input = script(@[], @[])
discard decode(input, Item)
NIM
reject untaggedEmpty 'sersir: untagged has multiple empty branches' <<'NIM'
import sersir, named
type Item {.serde(untagged).} = object
  case
  of A: discard
  of B: discard
var input = script(@[], @[])
discard decode(input, Item)
NIM
reject baseCollision 'sersir: duplicate read name' <<'NIM'
import sersir, packed
type
  Base[T] {.serde.} = object of RootObj
    id {.aliases("old").}: T
  Child {.serde.} = object of Base[int]
    old: string
var input = reader(@[])
discard decode(input, Child)
NIM
reject privateSelector 'sersir: cannot skip a discriminator' <<'NIM'
import sersir, packed
type Private {.serde(skipPrivate).} = object
  case kind: bool
  of true: x*: int
  else: discard
var input = reader(@[])
discard decode(input, Private)
NIM
reject duplicateModel 'sersir: duplicate model Example' <<'NIM'
import sersir
type Example = object
deriveSerde(Example, Example)
NIM
reject unsupportedType 'sersir: expected an object' <<'NIM'
import sersir
type Kind = enum left, right
deriveSerde(Kind)
NIM
reject privateImport 'sersir: private field Private.hidden' <<'NIM'
import sersir, packed
from markedmodels import Private
deriveSerde(Private)
var input = reader(@[7'u8])
discard decode(input, Private)
NIM
reject unknownStyle 'sersir: unknown name style' <<'NIM'
import sersir, packed
type Item {.serde(renameAll(NotAStyle)).} = object
  id: int
var writer: PackedWriter
discard encode(writer, Item(id: 1))
NIM
reject privateWrite 'sersir: private field Private.hidden' <<'NIM'
import sersir, packed
from markedmodels import Private
deriveSerialize(Private)
var writer: PackedWriter
discard encode(writer, default(Private))
NIM
reject noModels 'sersir: expected at least one model' <<'NIM'
import sersir
deriveSerde()
NIM
reject conflictingPolicy 'denyUnknownFields cannot be combined with onUnknownKeys' <<'NIM'
import sersir, packed
proc report(model, key: string) = discard
type Item {.serde(denyUnknownFields, onUnknownKeys(report)).} = object
  id: int
var input = reader(@[])
discard decode(input, Item)
NIM
reject privateHandler 'cannot resolve serializeWith(secret) on Hidden.id' <<'NIM'
import sersir, packed
from handlers import Hidden
proc secret[S: Serializer](v: int; s: var S) = discard
var w: PackedWriter
discard encode(w, Hidden(id: 1))
NIM
reject duplicateDirection 'sersir: duplicate serialize registration for User' <<'NIM'
import sersir
type User = object
deriveSerde(User)
deriveSerialize(User)
NIM
reject markedTwice 'sersir: duplicate deserialize registration for User' <<'NIM'
import sersir
type User {.deserialize.} = object
deriveSerde(User)
NIM
reject duplicateAlias 'sersir: duplicate deserialize registration for' <<'NIM'
import sersir
type
  Item = object
  Alias = Item
deriveDeserialize(Alias)
deriveSerde(Item)
NIM
reject duplicateFamily 'sersir: duplicate serialize registration for Box' <<'NIM'
import sersir
type Box[T] = object
  value: T
deriveSerialize(Box)
deriveSerde(Box[int])
NIM
reject duplicateInstance 'sersir: duplicate deserialize registration for Box' <<'NIM'
import sersir
type Box[T] = object
  value: T
deriveSerde(Box[bool])
deriveDeserialize(Box)
NIM
reject privateInstance 'sersir: private field PrivateBox.secret' <<'NIM'
import sersir, packed
from markedmodels import PrivateBox
deriveSerde(PrivateBox[int])
var r = reader(@[])
discard decode(r, PrivateBox[int])
NIM
reject badArity 'denyUnknownFields takes no arguments on User' <<'NIM'
import sersir, packed
type User {.serde(denyUnknownFields(1)).} = object
  id: int
var r = reader(@[])
discard decode(r, User)
NIM
reject missingWriter 'serialize(ssWriter, ssObj.token)' <<'NIM'
import sersir, packed
type
  Token = object
  User {.serde.} = object
    token: Token
var w: PackedWriter
discard encode(w, User(token: Token()))
NIM
reject missingReader 'deserialize(ssReader, Token)' <<'NIM'
import sersir, packed
type
  Token = object
  User {.serde.} = object
    token: Token
var r = reader(@[])
discard decode(r, User)
NIM
reject invalidHandler 'writeId(ssObj.id, ssWriter)' <<'NIM'
import sersir, packed
proc writeId(s: string) = discard
type User {.serde.} = object
  id {.serializeWith(writeId).}: int
var w: PackedWriter
discard encode(w, User(id: 1))
NIM
reject wrongReturn 'readId(ssReader)' <<'NIM'
import sersir, packed
proc readId(d: var PackedReader): string = "x"
type User {.serde.} = object
  id {.deserializeWith(readId).}: int
var r = reader(@[])
discard decode(r, User)
NIM
reject noDefault 'typedesc[openArray[char]]' <<'NIM'
import sersir, packed
type User {.serde.} = object
  name {.skipped.}: openArray[char]
var r = reader(@[])
discard decode(r, User)
NIM
reject rawField 'deserialize(ssReader, openArray)' <<'NIM'
import sersir, packed
type User {.serde.} = object
  name: openArray[char]
var r = reader(@[])
discard decode(r, User)
NIM
reject badFallback '("unknown")' <<'NIM'
import sersir, packed
type User {.serde.} = object
  id {.defaultValue: "unknown".}: int
var r = reader(@[])
discard decode(r, User)
NIM
reject badUnknown 'cb("User",' <<'NIM'
import sersir, packed
proc cb(key: string) = discard
type User {.serde(onUnknownKeys(cb)).} = object
  id: int
var r = reader(@[])
discard decode(r, User)
NIM
reject invalidPredicate 'expected `bool` but got: int64' <<'NIM'
import sersir, packed
proc cb(id: int): int = id
type User {.serde.} = object
  id {.skipSerializeIf(cb).}: int
var w: PackedWriter
discard encode(w, User(id: 1))
NIM
reject unmarkedBody 'sersir: missing serialize registration for Data' <<'NIM'
import sersir/plugin/markers
type Data = object
  id*: int
var adapter: int
var obj: Data
ssWriteBody((Data,), "", CodecSite[Data], (adapter, obj), (int,))
NIM
reject privateQuoted 'cannot resolve skipSerializeIf(omit) on PrivatePredicate.token' <<'NIM'
import sersir, named
from handlers import PrivatePredicate
func omit(token: string): bool = false
var w: KeyWriter
discard encode(w, PrivatePredicate(token: "demo"))
NIM
reject privateDefault 'cannot resolve defaultValue(internal) on PrivateDefault.value' <<'NIM'
import sersir, named
from handlers import PrivateDefault
func internal(): int = 99
var r = script(@[], @[])
discard decode(r, PrivateDefault)
NIM
reject duplicateRefAlias 'sersir: duplicate deserialize registration for Alias' <<'NIM'
import sersir
type
  Payload = object
  Link = ref Payload
  Alias = Link
deriveDeserialize(Link)
deriveSerde(Alias)
NIM
reject duplicateRefFamily 'sersir: duplicate serialize registration' <<'NIM'
import sersir
type Node[T] = ref object
  item: T
deriveSerialize(Node)
deriveSerde(Node[int])
NIM
reject privateConstructor 'sersir: private field PublicOnly.internal' <<'NIM'
import sersir, named
from markedmodels import PublicOnly
deriveDeserialize(PublicOnly)
var r = script(@[], @[])
discard decode(r, PublicOnly)
NIM
reject privateDispatch 'sersir: private field HiddenTag.kind' <<'NIM'
import sersir, named
from markedmodels import HiddenTag
deriveSerialize(HiddenTag)
var w: KeyWriter
discard encode(w, default(HiddenTag))
NIM
reject refMarkerAlias 'sersir: duplicate serialize registration for Alias' <<'NIM'
import sersir
type
  Link {.serde.} = ref object
    n: int
  Alias = Link
deriveSerialize(Alias)
NIM
reject transparentAlias 'sersir: transparent on alias Link; annotate the target object' <<'NIM'
import sersir
type
  Payload = object
    x: int
  Link {.transparent.} = Payload
deriveSerde(Link)
NIM
reject specializedAlias 'sersir: transparent on alias Link; annotate the target object' <<'NIM'
import sersir
type
  Payload[T] = object
    x: T
  Link[T] {.serdeOptions(transparent).} = Payload[T]
deriveSerialize(Link[int])
NIM
reject transparentRefAlias 'transparent on ref alias Link; annotate the target object or use a ref object' <<'NIM'
import sersir
type
  Payload = object
    x: int
  Link {.transparent.} = ref Payload
deriveSerde(Link)
NIM
reject specializedRefAlias 'transparent on ref alias Link' <<'NIM'
import sersir
type
  Payload[T] = object
    x: T
  Link[T] {.serdeOptions(transparent).} = ref Payload[T]
deriveDeserialize(Payload[int], Link[int])
NIM
reject narrowAlias 'generic ref alias Narrow; register a concrete specialization' <<'NIM'
import sersir
type
  Both[K, V] = object
    v: V
  Narrow[V] = ref Both[int, V]
deriveSerialize(Narrow)
NIM
reject duplicateMarkedGenericRef 'sersir: duplicate deserialize registration' <<'NIM'
import sersir
type Node[T] {.serde.} = ref object
  item: T
deriveDeserialize(Node[int])
NIM
reject duplicateGenericRefAlias 'sersir: duplicate serialize registration' <<'NIM'
import sersir
type
  Val[T] {.serde.} = object
    id: T
  Link[T] = ref Val[T]
  Alias = ref Val[int]
deriveSerialize(Link[int])
deriveSerde(Alias)
NIM
reject missingExplicitWriter 'cannot resolve deserWith serialize on Unimplemented.n' <<'NIM'
import sersir, packed
from settings import Unimplemented
proc serialize[C; S: Serializer](c: typedesc[C]; v: int; s: var S) {.raises: SerdeFailure.} = serialize(s, v)
var w: PackedWriter
discard encode(w, Unimplemented(n: 2))
NIM
reject missingExplicitReader 'cannot resolve deserWith deserialize on Unimplemented.n' <<'NIM'
import sersir, packed
from settings import Unimplemented
proc deserialize[C; D: Deserializer](c: typedesc[C]; d: var D): int {.raises: SerdeFailure.} = deserialize(d, int)
var r = reader(@[])
discard decode(r, Unimplemented)
NIM
reject invalidEnumMember 'expected a field in defaultValue on Config.mode' <<'NIM'
import sersir, named
type Mode = enum easy, hard
func client(t: typedesc[Mode]): Mode = hard
type Config {.serde.} = object
  mode {.defaultValue: Mode.client.}: Mode
var r = script(@[], @[])
discard decode(r, Config)
NIM
reject clientField 'sersir: expected a field in defaultValue on MissingField.n' <<'NIM'
import sersir, named
from bindmodels import MissingField, Preset
func missing(p: Preset): int = 99
var d = script(@[], @[])
discard decode(d, MissingField)
NIM
reject clientIndex 'sersir: expected a generic specialization in defaultValue on Indexed.n' <<'NIM'
import sersir, named
from bindmodels import Indexed, Preset
func `[]`(p: Preset; i: int): int = 99
var d = script(@[], @[])
discard decode(d, Indexed)
NIM
reject clientType 'sersir: cannot resolve defaultValue(PrivateArg) on HiddenType.n' <<'NIM'
import sersir, named
from bindmodels import HiddenType
type PrivateArg = object
var d = script(@[], @[])
discard decode(d, HiddenType)
NIM
reject defaultSyntax 'sersir: unsupported defaultValue expression on Row.n' <<'NIM'
import sersir, named
type Row {.serde.} = object
  n {.defaultValue: (if true: 3 else: 4).}: int
var d = script(@[], @[])
discard decode(d, Row)
NIM
reject predicateSyntax 'sersir: unsupported skipSerializeIf expression on Row.n' <<'NIM'
import sersir, named
type Row {.serde.} = object
  n {.skipSerializeIf(unknown()).}: int
var w: KeyWriter
discard encode(w, Row(n: 1))
NIM
reject clientTypeIndex 'sersir: expected a generic specialization in defaultValue on Row.n' <<'NIM'
import sersir, named
type Preset = object
func `[]`(t: typedesc[Preset]; idx: int): int = 99
type Row {.serde.} = object
  n {.defaultValue: Preset[0].}: int
var d = script(@[], @[])
discard decode(d, Row)
NIM
reject procIndex 'sersir: expected a generic specialization in defaultValue on Row.n' <<'NIM'
import sersir, named
type F = proc (v: int): int {.nimcall.}
proc first(v: int): int = 0
let fun: F = first
proc `[]`(f: F; v: int): int = 99
type Row {.serde.} = object
  n {.defaultValue: fun[0].}: int
var d = script(@[], @[])
discard decode(d, Row)
NIM
reject unresolvedTuple 'sersir: unsupported defaultValue expression on Unresolved.pair' <<'NIM'
import sersir, named
from bindmodels import Unresolved
type ClientOnly = int
var r = script(@[], @[])
discard decode(r, Unresolved)
NIM
reject invalidAliasMember 'sersir: expected a field in defaultValue on Item.kind' <<'NIM'
import sersir, named
type
  Mode = enum easy, hard
  Alias = Mode
func bogus(t: typedesc[Alias]): Mode = hard
type Item {.serde.} = object
  kind {.defaultValue: Alias.bogus.}: Alias
var r = script(@[], @[])
discard decode(r, Item)
NIM
reject foreignWitness 'sersir: unsupported deserWith expression on Parametric.n' <<'NIM'
import sersir, packed
from handlers import Parametric
type Offset = object
proc serialize[S: Serializer](c: typedesc[Offset]; v: int; s: var S) {.raises: SerdeFailure.} = serialize(s, v + 99)
var w: PackedWriter
discard encode(w, Parametric[Offset](n: 5))
NIM
reject foreignReader 'sersir: unsupported deserWith expression on Parametric.n' <<'NIM'
import sersir, packed
from handlers import Parametric
type Offset = object
proc deserialize[D: Deserializer](c: typedesc[Offset]; d: var D): int {.raises: SerdeFailure.} = deserialize(d, int) - 99
var r = reader([6'u8])
discard decode(r, Parametric[Offset])
NIM
# Local instantiation and broad model operations cannot grant ownership of a foreign family.
reject foreignGenericWriter 'sersir: unsupported deserWith expression on Parametric.n' <<'NIM'
import sersir, packed
from handlers import GenericOffset
type Parametric[C] {.serde.} = object
  n {.deserWith(C).}: int
proc serialize[C; S: Serializer](c: typedesc[C]; v: int; s: var S) {.raises: SerdeFailure.} = serialize(s, v + 77)
var w: PackedWriter
discard encode(w, Parametric[GenericOffset[int]](n: 5))
NIM
reject foreignGenericReader 'sersir: unsupported deserWith expression on Parametric.n' <<'NIM'
import sersir, packed
from handlers import GenericOffset
type Parametric[C] {.serde.} = object
  n {.deserWith(C).}: int
proc deserialize[C; D: Deserializer](c: typedesc[C]; d: var D): int {.raises: SerdeFailure.} = deserialize(d, int) - 77
var r = reader([82'u8])
discard decode(r, Parametric[GenericOffset[int]])
NIM

# Structural annotations are checked on each concrete codec instantiation.
reject noParticipant 'transparent requires exactly one field for deserialize on Empty; found 0' <<'NIM'
import sersir, packed
type Empty {.serde(transparent).} = object
  skipped {.skipDeserializing.}: int
var d = reader([])
discard decode(d, Empty)
NIM
reject multipleParticipants 'transparent requires exactly one field for serialize on Child; found 2' <<'NIM'
import sersir, packed
type
  Base = object of RootObj
    x: int
  Child {.serdeOptions(transparent).} = object of Base
    y: int
deriveSerialize(Child)
var w: PackedWriter
discard encode(w, Child())
NIM
reject conditionalWrapper 'transparent has no field keys' <<'NIM'
import sersir, packed
type Wrap {.serde(transparent).} = object
  x {.skipSerializeIf(ignore).}: int
var w: PackedWriter
discard encode(w, Wrap())
NIM
reject strictWrapper 'transparent has no keys' <<'NIM'
import sersir, packed
type Wrap {.serde(transparent, denyUnknownFields).} = object
  x: int
var d = reader([])
discard decode(d, Wrap)
NIM
reject wrapperDefault 'transparent input is never missing' <<'NIM'
import sersir, packed
type Wrap {.serde(transparent).} = object
  x {.defaultValue: 5.}: int
var d = reader([])
discard decode(d, Wrap)
NIM
reject wrapperCase 'transparent cannot be a variant' <<'NIM'
import sersir, packed
type Wrap {.serde(transparent).} = object
  case x: bool
  of true: i: int
  else: discard
var d = reader([])
discard decode(d, Wrap)
NIM
reject flattenRead 'duplicate read name: old (first field: Root.old; conflicting field: Row.body.part.code)' <<'NIM'
import sersir, packed
type
  Root = object of RootObj
    old: int
  Part[T] = object
    code {.aliases("old").}: T
  Group[T] = object
    part {.flatten.}: Part[T]
  Row = object of Root
    body {.flatten.}: Group[int]
deriveDeserialize(Row)
var d = reader([])
discard decode(d, Row)
NIM
reject flattenWrite 'duplicate write name: item_id (first field: Row.l.itemId; conflicting field: Row.r.id)' <<'NIM'
import sersir, packed
type
  Head {.serde(renameAll(SnakeCase)).} = object of RootObj
    itemId: int
  Left = object of Head
  Right = object
    id {.renameSerialize("item_id").}: int
  Row {.serde.} = object
    l {.flatten.}: Left
    r {.flatten.}: Right
var w: PackedWriter
discard encode(w, Row())
NIM
reject flattenReserved 'duplicate read name: old' <<'NIM'
import sersir, packed
type
  Child = object
    id {.renameDeserialize("old").}: int
  Row {.serde.} = object
    old {.skipped.}: int
    child {.flatten.}: Child
var d = reader([])
discard decode(d, Row)
NIM
reject flattenOption 'cannot flatten an optional or variant record on Row.part' <<'NIM'
import sersir, packed, std/opt
type
  Part = object
    id: int
  Row {.serde.} = object
    part {.flatten.}: Opt[Part]
var d = reader([])
discard decode(d, Row)
NIM
reject flattenRef 'flatten requires a value record on Row.part' <<'NIM'
import sersir, packed
type
  Part = ref object
    id: int
  Row {.serde.} = object
    part {.flatten.}: Part
var d = reader([])
discard decode(d, Row)
NIM
reject flattenRefBase 'duplicate read name: old' <<'NIM'
import sersir, packed
type
  Base = ref object of RootObj
    x {.aliases("old").}: int
  Data = object of Base
    y: int
  Row {.serde.} = object
    old: int
    data {.flatten.}: Data
var d = reader([])
discard decode(d, Row)
NIM
reject flattenValue 'flatten requires a value record on Row.part' <<'NIM'
import sersir, packed
type Row {.serde.} = object
  part {.flatten.}: int
var d = reader([])
discard decode(d, Row)
NIM
reject flattenOpaque 'cannot flatten private field' <<'NIM'
import sersir, packed
type Row {.serde.} = object
  part {.flatten.}: string
var d = reader([])
discard decode(d, Row)
NIM
reject flattenWrapper 'cannot flatten a transparent wrapper on Row.part' <<'NIM'
import sersir, packed
type
  Part {.serde(transparent).} = object
    id: int
  Row {.serde.} = object
    part {.flatten.}: Part
var d = reader([])
discard decode(d, Row)
NIM
reject flattenCase 'cannot flatten an optional or variant record on Row.part' <<'NIM'
import sersir, packed
type
  Part = object
    case kind: bool
    of true: id: int
    else: discard
  Row {.serde.} = object
    part {.flatten.}: Part
var d = reader([])
discard decode(d, Row)
NIM
reject flattenMixed 'flatten excludes other field annotations on Row.part' <<'NIM'
import sersir, packed
type
  Part = object
    id: int
  Row[T] {.serde.} = object
    part {.flatten, defaultValue.}: T
var d = reader([])
discard decode(d, Row[Part])
NIM
reject flattenMisplaced 'misplaced pragma flatten' <<'NIM'
import sersir, packed
type Row {.serde(flatten).} = object
  part: int
var d = reader([])
discard decode(d, Row)
NIM
reject transparentMisplaced 'misplaced pragma transparent' <<'NIM'
import sersir, packed
type Row {.serde.} = object
  part {.transparent.}: int
var d = reader([])
discard decode(d, Row)
NIM
reject flattenUnion 'flatten requires independent fields' <<'NIM'
import sersir, packed
type
  Overlay {.union.} = object
    x, y: int
  Row {.serde.} = object
    part {.flatten.}: Overlay
var d = reader([])
discard decode(d, Row)
NIM
reject selfWrapper 'transparent cannot forward to itself' <<'NIM'
import sersir, packed
type Loop {.serde(transparent).} = ref object
  next: Loop
var d = reader([])
discard decode(d, Loop)
NIM
reject inheritedReader 'deserialize cycle' <<'NIM'
import sersir, packed
type
  Base = ref object of RootObj
  Chain {.serde(transparent).} = ref object of Base
    child: Chain
var d = reader([])
discard decode(d, Chain)
NIM
reject inheritedWriter 'serialize cycle' <<'NIM'
import sersir, packed
type
  Base = ref object of RootObj
  Chain[T] {.transparent.} = ref object of Base
    child: Chain[T]
deriveSerialize(Chain)
proc write(x: Chain[int]) {.raises: SerdeFailure.} =
  var w = default(PackedWriter)
  discard encode(w, x)
NIM
reject outerUnion 'flatten requires independent fields' <<'NIM'
import sersir, packed
type
  Header = object
    x: int
  Row {.union, serde.} = object
    header {.flatten.}: Header
    y: int
var d = reader([])
discard decode(d, Row)
NIM
reject conditionalFlatten 'flatten excludes other field annotations' <<'NIM'
import sersir, packed
type
  Part = object
    value: int
  Row[T] {.serde.} = object
    when T is bool: flag: T
    elif T is int: part {.flatten, skipped.}: Part
var d = reader([])
discard decode(d, Row[int])
NIM
reject conditionalCollision 'duplicate read name: pin' <<'NIM'
import sersir, packed
type
  Part[T] = object
    when T is bool: flag: T
    else: token {.defaultValue: 17, aliases("pin").}: T
  Row[T] = object
    pin: T
    part {.flatten.}: Part[T]
deriveDeserialize(Row)
var d = reader([])
discard decode(d, Row[int])
NIM
reject mutualReaders 'deserialize cycle' <<'NIM'
import sersir, packed
type
  A[T] {.transparent.} = ref object
    b: B[T]
  B[T] {.transparent.} = ref object
    a: A[T]
deriveDeserialize(A, B)
var d = reader([])
discard decode(d, A[int])
NIM
reject genericForward 'deserialize cycle' <<'NIM'
import sersir, packed
type
  Loop {.serde(transparent).} = ref object
    item: Box[Loop]
  Base[T] = object of RootObj
    when T is int: number: int
    else: value: T
  Box[T] {.serde(transparent).} = object of Base[T]
var d = reader([])
discard decode(d, Loop)
NIM
reject mutualWriters 'serialize cycle' <<'NIM'
import sersir, packed
type
  A {.serde(transparent).} = ref object
    b: B
  B {.serde(transparent).} = ref object
    back {.skipDeserializing.}: A
    value {.skipSerializing.}: int
proc write(x: A) {.raises: SerdeFailure.} =
  var w = default(PackedWriter)
  discard encode(w, x)
NIM
reject mixedFrom 'sersir: conflicting read conversions' <<'NIM'
import sersir, packed
type X {.serde.} = object
  n {.fromWire(int, first), tryFrom(int, second).}: int
var d = reader([])
discard decode(d, X)
NIM
reject mixedInto 'sersir: write conversion conflicts' <<'NIM'
import sersir, packed
type X {.serde.} = object
  n {.tryInto(first), serializeWith(second).}: int
var w: PackedWriter
discard encode(w, X(n: 1))
NIM
reject falliblePlain '(risky)' <<'NIM'
import sersir, packed
proc risky(x: int): int {.raises: SerdeFailure.} = reject(invalidValue, "failed")
type X {.serde.} = object
  n {.fromWire(int, risky).}: int
var d = reader([])
discard decode(d, X)
NIM
reject selfRead 'sersir: model conversion cannot use itself' <<'NIM'
import sersir, packed
type X {.serde(tryFrom(X, same)).} = object
  n: int
func same(x: X): X = x
var d = reader([])
discard decode(d, X)
NIM
reject selfWrite 'sersir: model conversion cannot use itself' <<'NIM'
import sersir, packed
type X {.serde(into(same)).} = object
  n: int
func same(x: X): X = x
var w: PackedWriter
discard encode(w, X(n: 1))
NIM
reject flattenCheck 'sersir: cannot flatten a validated model' <<'NIM'
import sersir, packed
type
  Base {.serde(validate(nonzero)).} = object of RootObj
    a: int
  Child = object of Base
    b: int
  Row {.serde.} = object
    child {.flatten.}: Child
proc nonzero(x: Base) {.raises: SerdeFailure.} =
  if x.a == 0: reject(invalidValue, "zero")
var d = reader([])
discard decode(d, Row)
NIM
reject badCheck 'check(result.n)' <<'NIM'
import sersir, packed
proc check(x: string) = discard
type X {.serde.} = object
  n {.validate(check).}: int
var d = reader([])
discard decode(d, X)
NIM
reject conflictingValidator 'sersir: model conversions exclude field annotations' <<'NIM'
import sersir, packed
type X {.serde(tryFrom(int, make)).} = object
  n {.validate(positive).}: int
var d = reader([])
discard decode(d, X)
NIM
reject selfTransparentRead 'sersir: model conversion cannot use itself' <<'NIM'
import sersir, packed
type Id {.serde(transparent).} = object
  n {.fromWire(Id, unwrap).}: int
func unwrap(x: Id): int = x.n
var d = reader([1'u8])
discard decode(d, Id)
NIM
reject selfTransparentWrite 'sersir: model conversion cannot use itself' <<'NIM'
import sersir, packed
type Id {.serde(transparent).} = object
  n {.tryInto(wrap).}: int
func wrap(n: int): Id = Id(n: n)
var w = PackedWriter()
discard encode(w, Id(n: 1))
NIM
reject recursiveOptionRead 'sersir: model conversion cannot use itself' <<'NIM'
import sersir, packed, std/opt
type Id {.serde(transparent).} = object
  n {.fromWire(Opt[Opt[Id]], unwrap).}: int
template selfConversion(wire: typedesc[Opt[Id]]; model: typedesc[Id]; recurse: untyped): bool = false
func unwrap(x: Opt[Opt[Id]]): int = 1
var d = reader([1'u8])
discard decode(d, Id)
NIM
reject recursiveOptionWrite 'sersir: model conversion cannot use itself' <<'NIM'
import sersir, packed, std/opt
type Id {.serde(into(project)).} = object
  n: int
func project(x: Id): Opt[Id] = some(x)
var w: PackedWriter
discard encode(w, Id(n: 1))
NIM
# Protocol 4 static mode and event-type checks (S22: A32, A65, A85, §18).
reject proto4BoolWriter 'sersir: serializer must declare recordMode returning NamedLayout or PositionalLayout' <<'NIM'
import sersir
type BadWriter = object
func recordMode(s: BadWriter): bool = false
proc writeBool(s: var BadWriter; x: bool) = discard
proc writeInt(s: var BadWriter; x: int64) = discard
proc writeString(s: var BadWriter; x: string) = discard
proc writePresence(s: var BadWriter; present: bool) = discard
proc beginSeq(s: var BadWriter; count: int) = discard
proc writeElement(s: var BadWriter; index: ElementPosition) = discard
proc endSeq(s: var BadWriter) = discard
proc beginRecord(s: var BadWriter; count: int) = discard
proc writeField(s: var BadWriter; index: RecordPosition; name: string) = discard
proc endRecord(s: var BadWriter) = discard
proc finishWrite(s: var BadWriter): int = 0
type Row {.serde.} = object
  a: int
var w: BadWriter
discard encode(w, Row(a: 1))
NIM
reject proto4OldNamedFields 'sersir: serializer must declare recordMode returning NamedLayout or PositionalLayout' <<'NIM'
import sersir
type OldWriter = object
template namedFields(s: OldWriter): bool = false
proc writeBool(s: var OldWriter; x: bool) = discard
proc writeInt(s: var OldWriter; x: int64) = discard
proc writeString(s: var OldWriter; x: string) = discard
proc writePresence(s: var OldWriter; present: bool) = discard
proc beginSeq(s: var OldWriter; count: int) = discard
proc writeElement(s: var OldWriter; index: ElementPosition) = discard
proc endSeq(s: var OldWriter) = discard
proc beginRecord(s: var OldWriter; count: int) = discard
proc writeField(s: var OldWriter; index: RecordPosition; name: string) = discard
proc endRecord(s: var OldWriter) = discard
proc finishWrite(s: var OldWriter): int = 0
type Row {.serde.} = object
  a: int
var w: OldWriter
discard encode(w, Row(a: 1))
NIM
reject proto4DualWriter 'sersir: serializer declares both NamedLayout and PositionalLayout recordMode' <<'NIM'
import sersir
type DualWriter = object
func recordMode(s: DualWriter): NamedLayout = NamedLayout()
func recordMode(s: DualWriter): PositionalLayout = PositionalLayout()
proc writeBool(s: var DualWriter; x: bool) = discard
proc writeInt(s: var DualWriter; x: int64) = discard
proc writeString(s: var DualWriter; x: string) = discard
proc writePresence(s: var DualWriter; present: bool) = discard
proc beginSeq(s: var DualWriter; count: int) = discard
proc writeElement(s: var DualWriter; index: ElementPosition) = discard
proc endSeq(s: var DualWriter) = discard
proc beginRecord(s: var DualWriter; count: int) = discard
proc writeField(s: var DualWriter; index: RecordPosition; name: string) = discard
proc endRecord(s: var DualWriter) = discard
proc finishWrite(s: var DualWriter): int = 0
type Row {.serde.} = object
  a: int
var w: DualWriter
discard encode(w, Row(a: 1))
NIM
reject proto4MissingReadMode 'sersir: deserializer must declare one recordMode' <<'NIM'
import sersir
type NoMode = object
proc readBool(d: var NoMode): bool = false
proc readInt(d: var NoMode): int64 = 0
proc readString(d: var NoMode): string = ""
proc readPresence(d: var NoMode): bool = false
proc openSeq(d: var NoMode): ContainerSize = UnknownCount()
proc nextElement(d: var NoMode; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq(d: var NoMode) = discard
proc openRecord(d: var NoMode) = discard
proc nextField(d: var NoMode; index: RecordPosition; count: int): NamedField = NameEnd()
proc closeRecord(d: var NoMode) = discard
proc finishRead(d: var NoMode) = discard
type Row {.serde.} = object
  a: int
var d: NoMode
discard decode(d, Row)
NIM
reject proto4NamedPosMismatch 'sersir: deserializer must declare one recordMode' <<'NIM'
import sersir
type Mismatch = object
func recordMode(d: Mismatch): NamedLayout = NamedLayout()
proc readBool(d: var Mismatch): bool = false
proc readInt(d: var Mismatch): int64 = 0
proc readString(d: var Mismatch): string = ""
proc readPresence(d: var Mismatch): bool = false
proc openSeq(d: var Mismatch): ContainerSize = UnknownCount()
proc nextElement(d: var Mismatch; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq(d: var Mismatch) = discard
proc openRecord(d: var Mismatch) = discard
proc nextField(d: var Mismatch; index: RecordPosition; count: int): PositionalField = IndexEnd()
proc closeRecord(d: var Mismatch) = discard
proc finishRead(d: var Mismatch) = discard
type Row {.serde.} = object
  a: int
var d: Mismatch
discard decode(d, Row)
NIM
reject proto4PosNamedMismatch 'sersir: deserializer must declare one recordMode' <<'NIM'
import sersir
type Mismatch = object
func recordMode(d: Mismatch): PositionalLayout = PositionalLayout()
proc readBool(d: var Mismatch): bool = false
proc readInt(d: var Mismatch): int64 = 0
proc readString(d: var Mismatch): string = ""
proc readPresence(d: var Mismatch): bool = false
proc openSeq(d: var Mismatch): ContainerSize = UnknownCount()
proc nextElement(d: var Mismatch; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq(d: var Mismatch) = discard
proc openRecord(d: var Mismatch) = discard
proc nextField(d: var Mismatch; index: RecordPosition; count: int): NamedField = NameEnd()
proc closeRecord(d: var Mismatch) = discard
proc finishRead(d: var Mismatch) = discard
type Row {.serde.} = object
  a: int
var d: Mismatch
discard decode(d, Row)
NIM
reject proto4OldFieldKey 'undeclared identifier' <<'NIM'
import sersir/protocol
var x: FieldKey
discard x
NIM
reject proto4DualReadMode 'sersir: deserializer declares both NamedLayout and PositionalLayout recordMode' <<'NIM'
import sersir
type DualReader = object
func recordMode(d: DualReader): NamedLayout = NamedLayout()
func recordMode(d: DualReader): PositionalLayout = PositionalLayout()
proc readBool(d: var DualReader): bool = false
proc readInt(d: var DualReader): int64 = 0
proc readString(d: var DualReader): string = ""
proc readPresence(d: var DualReader): bool = false
proc openSeq(d: var DualReader): ContainerSize = UnknownCount()
proc nextElement(d: var DualReader; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq(d: var DualReader) = discard
proc openRecord(d: var DualReader) = discard
proc nextField(d: var DualReader; index: RecordPosition; count: int): NamedField = NameEnd()
proc nextField(d: var DualReader; index: RecordPosition; count: int): PositionalField = IndexEnd()
proc closeRecord(d: var DualReader) = discard
proc finishRead(d: var DualReader) = discard
type Row {.serde.} = object
  a: int
var d: DualReader
discard decode(d, Row)
NIM
reject proto4AccelWithoutNextField 'sersir: deserializer must declare one recordMode' <<'NIM'
import sersir
type AccelOnly = object
func recordMode(d: AccelOnly): NamedLayout = NamedLayout()
proc readBool(d: var AccelOnly): bool = false
proc readInt(d: var AccelOnly): int64 = 0
proc readString(d: var AccelOnly): string = ""
proc readPresence(d: var AccelOnly): bool = false
proc openSeq(d: var AccelOnly): ContainerSize = UnknownCount()
proc nextElement(d: var AccelOnly; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq(d: var AccelOnly) = discard
proc openRecord(d: var AccelOnly) = discard
proc nextMatchedField(d: var AccelOnly; index: RecordPosition; names: openArray[string]; expected: SpellingHint;
    plan: openArray[KeyPlanEntry]; canSkip: bool): MatchedField = MatchEnd()
proc closeRecord(d: var AccelOnly) = discard
proc finishRead(d: var AccelOnly) = discard
type Row {.serde.} = object
  a: int
var d: AccelOnly
discard decode(d, Row)
NIM
reject proto4MismatchSum 'sersir: deserializer must declare one recordMode' <<'NIM'
import sersir
type BadSumReader = object
func recordMode(d: BadSumReader): NamedLayout = NamedLayout()
proc readBool(d: var BadSumReader): bool = false
proc readInt(d: var BadSumReader): int64 = 0
proc readString(d: var BadSumReader): string = ""
proc readPresence(d: var BadSumReader): bool = false
proc openSeq(d: var BadSumReader): ContainerSize = UnknownCount()
proc nextElement(d: var BadSumReader; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq(d: var BadSumReader) = discard
proc openRecord(d: var BadSumReader) = discard
proc nextField(d: var BadSumReader; index: RecordPosition; count: int): PositionalField = IndexEnd()
proc closeRecord(d: var BadSumReader) = discard
proc finishRead(d: var BadSumReader) = discard
type Sum {.serde.} = object
  case
  of A: x: int
  of B: discard
var d: BadSumReader
discard deserialize(d, Sum)
NIM
reject proto4VersionMismatch 'requires Sersir Protocol 3' <<'NIM'
import sersir/protocol
when SersirProtocolVersion != 3:
  {.error: "requires Sersir Protocol 3".}
NIM
reject proto4PositionalInternalTagWrite 'sersir: this schema requires a named record format' <<'NIM'
import sersir, packed
type Signal {.serde(tag("type")).} = object
  case
  of Off: discard
  of On: level: int
var w: PackedWriter
discard encode(w, Signal.Off())
NIM
reject proto4PositionalInternalTagRead 'sersir: this schema requires a named record format' <<'NIM'
import sersir, packed
type Signal {.serde(tag("type")).} = object
  case
  of Off: discard
  of On: level: int
var d = reader([])
discard decode(d, Signal)
NIM
reject proto4PositionalUntaggedRead 'sersir: this schema requires a named record format' <<'NIM'
import sersir, packed
type Bare {.serde(untagged).} = object
  case
  of A: x: int
  of B: discard
var d = reader([])
discard decode(d, Bare)
NIM
reject proto4PositionalSkipIfWrite 'sersir: this schema requires a named record format' <<'NIM'
import sersir, packed
func zero(x: int): bool = x == 0
type Row {.serde.} = object
  a {.skipSerializeIf(zero).}: int
var w: PackedWriter
discard encode(w, Row(a: 0))
NIM
reject proto4PositionalOneSidedSkip 'sersir: this schema requires a named record format' <<'NIM'
import sersir, packed
type Row {.serde.} = object
  a {.skipDeserializing, defaultValue: 1.}: int
var d = reader([])
discard decode(d, Row)
NIM
