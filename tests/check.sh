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
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
run() { "$compiler" --silentMake --path:"$PWD/src" --path:"$PWD/tests" --nimcache:"$tmp/cache" "$@"; }
for test in tests/t*.nim; do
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
reject missingWriter 'sersir: missing serialize codec on User.token' <<'NIM'
import sersir, packed
type
  Token = object
  User {.serde.} = object
    token: Token
var w: PackedWriter
discard encode(w, User(token: Token()))
NIM
reject missingReader 'sersir: missing deserialize codec on User.token' <<'NIM'
import sersir, packed
type
  Token = object
  User {.serde.} = object
    token: Token
var r = reader(@[])
discard decode(r, User)
NIM
reject invalidHandler 'sersir: invalid serializeWith on User.id' <<'NIM'
import sersir, packed
proc writeId(s: string) = discard
type User {.serde.} = object
  id {.serializeWith(writeId).}: int
var w: PackedWriter
discard encode(w, User(id: 1))
NIM
reject wrongReturn 'sersir: invalid deserializeWith on User.id' <<'NIM'
import sersir, packed
proc readId(d: var PackedReader): string = "x"
type User {.serde.} = object
  id {.deserializeWith(readId).}: int
var r = reader(@[])
discard decode(r, User)
NIM
reject noDefault 'no default(T); provide defaultValue on User.name' <<'NIM'
import sersir, packed
type User {.serde.} = object
  name {.skipped.}: openArray[char]
var r = reader(@[])
discard decode(r, User)
NIM
reject rawField 'cannot deserialize openArray; use string or TextSpan' <<'NIM'
import sersir, packed
type User {.serde.} = object
  name: openArray[char]
var r = reader(@[])
discard decode(r, User)
NIM
reject badFallback 'invalid defaultValue on User.id' <<'NIM'
import sersir, packed
type User {.serde.} = object
  id {.defaultValue: "unknown".}: int
var r = reader(@[])
discard decode(r, User)
NIM
reject badUnknown 'invalid onUnknownKeys on User' <<'NIM'
import sersir, packed
proc cb(key: string) = discard
type User {.serde(onUnknownKeys(cb)).} = object
  id: int
var r = reader(@[])
discard decode(r, User)
NIM
reject invalidPredicate 'invalid skipSerializeIf on User.id' <<'NIM'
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
ssWriteBody(Data, "", system)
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
reject competingConversions 'sersir: competing conversions; use a model-local factory' <<'NIM'
import sersir, named
from rankowner import Competing
var d = script(@[], @[])
discard decode(d, Competing)
NIM
reject wrappedConversions 'sersir: competing conversions; use a model-local factory' <<'NIM'
import sersir, named
from rankowner import Wrapped
var d = script(@[], @[])
discard decode(d, Wrapped)
NIM
reject unsupportedMixed 'sersir: unsupported mixed overload; use a model-local factory' <<'NIM'
import sersir, named
from rankowner import Unsupported
var d = script(@[], @[])
discard decode(d, Unsupported)
NIM
