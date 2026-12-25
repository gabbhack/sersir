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
reject twoReaders 'sersir: conflicting read names' <<'NIM'
import sersir, packed
type User {.deserialize.} = object
  name {.renameDeserialize("old"), renamed("new").}: string
var input = reader(@[])
discard decode(input, User)
NIM
reject twoHooks 'sersir: conflicting node strategies: with cannot be combined with via on User.name' <<'NIM'
import sersir, packed
type Full = object
type User {.serde.} = object
  name {.with(Full), via(string).}: string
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
type User {.serialize.} = object
  name {.renameSerialize("nick").}: string
  nick: string
var w: PackedWriter
discard encode(w, User())
NIM
reject noKeys 'sersir: untagged branch needs a stable visible key' <<'NIM'
import sersir, packed
type Invisible {.serialize.} = object
  case kind {.untagged.}: bool
  of true: hidden {.skipSerializeIf(isZero).}: int
  else: discard
var w: PackedWriter
discard encode(w, Invisible())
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
  Header {.flattenable.} = object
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
reject unknownStyle 'sersir: unknown name style' <<'NIM'
import sersir, packed
type Item {.serde(renameAll(NotAStyle)).} = object
  id: int
var writer: PackedWriter
discard encode(writer, Item(id: 1))
NIM
reject conflictingPolicy 'denyUnknownFields cannot be combined with onUnknownKeys' <<'NIM'
import sersir, packed
proc report(key: string) = discard
type Item {.serde(denyUnknownFields, onUnknownKeys(report)).} = object
  id: int
var input = reader(@[])
discard decode(input, Item)
NIM
reject privateHandler 'cannot resolve with(SecretCodec) on Hidden.id' <<'NIM'
import sersir, packed
from handlers import Hidden
type SecretCodec = object
proc serialize[S: Serializer](s: var S; v: int; c: typedesc[SecretCodec]) = discard
var w: PackedWriter
discard encode(w, Hidden(id: 1))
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
reject invalidHandler 'Type mismatch' <<'NIM'
import sersir, packed
type BadCodec = object
proc serialize(s: string) = discard
type User {.serialize.} = object
  id {.with(BadCodec).}: int
var w: PackedWriter
discard encode(w, User(id: 1))
NIM
reject wrongReturn 'sersir: with codec deserialize must return declared target type on User.id' <<'NIM'
import sersir, packed
type BadCodec = object
proc deserialize(d: var PackedReader; t: typedesc[int]; c: typedesc[BadCodec]): string = "x"
type User {.deserialize.} = object
  id {.with(BadCodec).}: int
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
reject badUnknown 'too few arguments' <<'NIM'
import sersir, packed
proc cb(model, key: string) = discard
type User {.serde(onUnknownKeys(cb)).} = object
  id: int
var r = reader(@[])
discard decode(r, User)
NIM
reject invalidPredicate 'expected `bool` but got: int64' <<'NIM'
import sersir, packed
proc cb(id: int): int = id
type User {.serialize.} = object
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
reject privateDefault 'cannot resolve defaultWith(internal) on PrivateDefault.value' <<'NIM'
import sersir, named
from handlers import PrivateDefault
func internal(): int = 99
var r = script(@[], @[])
discard decode(r, PrivateDefault)
NIM
reject transparentAlias 'Type mismatch' <<'NIM'
import sersir, packed
type
  Payload = object
    x: int
  Link {.serde(transparent).} = Payload
var w: PackedWriter
discard encode(w, Link(x: 1))
NIM
reject specializedAlias 'Type mismatch' <<'NIM'
import sersir, packed
type
  Payload[T] = object
    x: T
  Link[T] {.serde(transparent).} = Payload[T]
var w: PackedWriter
discard encode(w, Link[int](x: 1))
NIM
reject transparentRefAlias 'Type mismatch' <<'NIM'
import sersir, packed
type
  Payload {.serde.} = object
    x: int
  Link {.serde(transparent).} = ref Payload
var w: PackedWriter
discard encode(w, Link(x: 1))
NIM
reject specializedRefAlias 'Type mismatch' <<'NIM'
import sersir, packed
type
  Payload[T] {.serde.} = object
    x: T
  Link[T] {.serde(transparent).} = ref Payload[T]
var w: PackedWriter
discard encode(w, Link[int](x: 1))
NIM
reject missingExplicitWriter 'Type mismatch' <<'NIM'
import sersir, packed
from settings import Unimplemented
var w: PackedWriter
discard encode(w, Unimplemented(n: 2))
NIM
reject missingExplicitReader 'Type mismatch' <<'NIM'
import sersir, packed
from settings import Unimplemented
var r = reader(@[])
discard decode(r, Unimplemented)
NIM
reject invalidEnumMember 'sersir: unsupported defaultValue expression on Config.mode; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)' <<'NIM'
import sersir, named
type Mode = enum easy, hard
func client(t: typedesc[Mode]): Mode = hard
type Config {.serde.} = object
  mode {.defaultValue: Mode.client.}: Mode
var r = script(@[], @[])
discard decode(r, Config)
NIM
reject clientField 'sersir: unsupported defaultValue expression on MissingField.n; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)' <<'NIM'
import sersir, named
from bindmodels import MissingField, Preset
func missing(p: Preset): int = 99
var d = script(@[], @[])
discard decode(d, MissingField)
NIM
reject clientIndex 'sersir: unsupported defaultValue expression on Indexed.n; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)' <<'NIM'
import sersir, named
from bindmodels import Indexed, Preset
func `[]`(p: Preset; i: int): int = 99
var d = script(@[], @[])
discard decode(d, Indexed)
NIM
reject clientType 'sersir: cannot resolve defaultWith(PrivateArg) on HiddenType.n' <<'NIM'
import sersir, named
from bindmodels import HiddenType
type PrivateArg = object
var d = script(@[], @[])
discard decode(d, HiddenType)
NIM
reject defaultSyntax 'sersir: unsupported defaultValue expression on Row.n; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)' <<'NIM'
import sersir, named
type Row {.serde.} = object
  n {.defaultValue: (if true: 3 else: 4).}: int
var d = script(@[], @[])
discard decode(d, Row)
NIM
reject predicateSyntax 'sersir: unsupported skipSerializeIf expression on Row.n' <<'NIM'
import sersir, named
type Row {.serialize.} = object
  n {.skipSerializeIf(unknown()).}: int
var w: KeyWriter
discard encode(w, Row(n: 1))
NIM
reject clientTypeIndex 'sersir: unsupported defaultValue expression on Row.n; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)' <<'NIM'
import sersir, named
type Preset = object
func `[]`(t: typedesc[Preset]; idx: int): int = 99
type Row {.serde.} = object
  n {.defaultValue: Preset[0].}: int
var d = script(@[], @[])
discard decode(d, Row)
NIM
reject procIndex 'sersir: unsupported defaultValue expression on Row.n; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)' <<'NIM'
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
reject unresolvedTuple 'sersir: unsupported defaultValue expression on Unresolved.pair; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)' <<'NIM'
import sersir, named
from bindmodels import Unresolved
type ClientOnly = int
var r = script(@[], @[])
discard decode(r, Unresolved)
NIM
reject invalidAliasMember 'sersir: unsupported defaultValue expression on Item.kind; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)' <<'NIM'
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
reject ambiguousWithCodec 'ambiguous call' <<'NIM'
import sersir, packed
type LocalTag = object
proc serialize[S: Serializer](s: var S; v: int; c: typedesc[LocalTag]) {.raises: SerdeFailure.} = serialize(s, v + 1)
proc serialize[S: Serializer](s: var S; v: int; c: typedesc[LocalTag]) {.raises: SerdeFailure.} = serialize(s, v + 2)
type Row {.serialize.} = object
  n {.with(LocalTag).}: int
var w: PackedWriter
discard encode(w, Row(n: 5))
NIM

# Structural annotations are checked on each concrete codec instantiation.
reject noParticipant 'transparent requires exactly one field for deserialize on Empty; found 0' <<'NIM'
import sersir, packed
type Empty {.deserialize(transparent).} = object
  skipped {.skipDeserializing.}: int
var d = reader([])
discard decode(d, Empty)
NIM
reject multipleParticipants 'transparent requires exactly one field for serialize on Child; found 2' <<'NIM'
import sersir, packed
type
  Base = object of RootObj
    x: int
  Child {.serialize(transparent).} = object of Base
    y: int
var w: PackedWriter
discard encode(w, Child())
NIM
reject conditionalWrapper 'transparent has no field keys' <<'NIM'
import sersir, packed
type Wrap {.serialize(transparent).} = object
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
  Part[T] {.flattenable.} = object
    code {.aliases("old").}: T
  Group[T] {.flattenable.} = object
    part {.flatten.}: Part[T]
  Row {.deserialize.} = object of Root
    body {.flatten.}: Group[int]
var d = reader([])
discard decode(d, Row)
NIM
reject flattenWrite 'duplicate write name: item_id (first field: Row.l.itemId; conflicting field: Row.r.id)' <<'NIM'
import sersir, packed
type
  Head {.serde(renameAll(SnakeCase)).} = object of RootObj
    itemId: int
  Left {.flattenable.} = object of Head
  Right {.flattenable.} = object
    id {.renameSerialize("item_id").}: int
  Row {.serialize.} = object
    l {.flatten.}: Left
    r {.flatten.}: Right
var w: PackedWriter
discard encode(w, Row())
NIM
reject flattenReserved 'duplicate read name: old' <<'NIM'
import sersir, packed
type
  Child {.flattenable.} = object
    id {.renameDeserialize("old").}: int
  Row {.deserialize.} = object
    old {.skipped.}: int
    child {.flatten.}: Child
var d = reader([])
discard decode(d, Row)
NIM
reject flattenOption 'cannot flatten an optional or variant record on Row.part' <<'NIM'
import sersir, packed, std/opt
type
  Part {.flattenable.} = object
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
  Data {.flattenable.} = object of Base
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
reject flattenOpaque 'sersir: cannot flatten string at Row.part; mark string with flattenable' <<'NIM'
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
reject flattenCase 'sersir: cannot flatten Part at Row.part; mark Part with flattenable' <<'NIM'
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
  Part {.flattenable.} = object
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
reject flattenUnion 'flatten cannot structurally traverse union Overlay via Row.part; write a manual whole-value projection' <<'NIM'
import sersir, packed
type
  Overlay {.union.} = object
    a, b: int
  Row {.serde.} = object
    part {.flatten.}: Overlay
var d = reader([])
discard decode(d, Row)
NIM
reject flattenUnionWrite 'flatten cannot structurally traverse union Overlay via Row.part; write a manual whole-value projection' <<'NIM'
import sersir, packed
type
  Overlay {.union.} = object
    a, b: int
  Row {.serde.} = object
    part {.flatten.}: Overlay
var w: PackedWriter
discard encode(w, Row())
NIM
reject flattenUnionAlias 'flatten cannot structurally traverse union Overlay via Row.part; write a manual whole-value projection' <<'NIM'
import sersir, packed
type
  Overlay {.union.} = object
    a, b: int
  Alias = Overlay
  Row {.serde.} = object
    part {.flatten.}: Alias
var d = reader([])
discard decode(d, Row)
NIM
reject unionWrite '(3, 13) Error: sersir: serialize cannot structurally traverse union Overlay; write a manual whole-value projection' <<'NIM'
import sersir, named
type
  Overlay {.union, serde.} = object
    a, b: int
var w: KeyWriter
discard encode(w, Overlay(a: 2))
NIM
reject unionRead '(3, 13) Error: sersir: deserialize cannot structurally traverse union Overlay; write a manual whole-value projection' <<'NIM'
import sersir, named
type
  Overlay {.union, serde.} = object
    a, b: int
var d = script(@[], @[])
discard decode(d, Overlay)
NIM
reject unionPragmaOrder 'deserialize cannot structurally traverse union Overlay; write a manual whole-value projection' <<'NIM'
import sersir, named
type
  Overlay {.serde, union.} = object
    a, b: int
var d = script(@[], @[])
discard decode(d, Overlay)
NIM
reject unionAliasWrite 'serialize cannot structurally traverse union Overlay; write a manual whole-value projection' <<'NIM'
import sersir, named
type
  Overlay {.union, serde.} = object
    a, b: int
  Alias = Overlay
var w: KeyWriter
var x: Alias = Overlay(a: 2)
discard encode(w, x)
NIM
reject unionAliasRead 'deserialize cannot structurally traverse union Overlay; write a manual whole-value projection' <<'NIM'
import sersir, named
type
  Overlay {.union, serde.} = object
    a, b: int
  Alias = Overlay
var d = script(@[], @[])
discard decode(d, Alias)
NIM
reject unionRefObjectWrite 'serialize cannot structurally traverse union RefOverlay; write a manual whole-value projection' <<'NIM'
import sersir, named
type
  RefOverlay {.union, serde.} = ref object
    a, b: int
var w: KeyWriter
discard encode(w, RefOverlay(a: 2))
NIM
reject unionRefObjectRead 'deserialize cannot structurally traverse union RefOverlay; write a manual whole-value projection' <<'NIM'
import sersir, named
type
  RefOverlay {.union, serde.} = ref object
    a, b: int
var d = script(@[], @[])
discard decode(d, RefOverlay)
NIM
reject unionInheritedWrite 'serialize cannot structurally traverse union BaseUnion via Child; write a manual whole-value projection' <<'NIM'
import sersir, named
type
  BaseUnion {.union.} = object of RootObj
    a, b: int
  Child {.serde.} = object of BaseUnion
    c: int
var w: KeyWriter
discard encode(w, Child(c: 1))
NIM
reject unionInheritedRead 'deserialize cannot structurally traverse union BaseUnion via Child; write a manual whole-value projection' <<'NIM'
import sersir, named
type
  BaseUnion {.union.} = object of RootObj
    a, b: int
  Child {.serde.} = object of BaseUnion
    c: int
var d = script(@[], @[])
discard decode(d, Child)
NIM
reject unionGenericWrite 'serialize cannot structurally traverse union GenUnion; write a manual whole-value projection' <<'NIM'
import sersir, named
type
  GenUnion[T] {.union, serde.} = object
    a, b: T
var w: KeyWriter
discard encode(w, GenUnion[int](a: 2))
NIM
reject unionGenericRead 'deserialize cannot structurally traverse union GenUnion; write a manual whole-value projection' <<'NIM'
import sersir, named
type
  GenUnion[T] {.union, serde.} = object
    a, b: T
var d = script(@[], @[])
discard decode(d, GenUnion[int])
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
  Chain[T] {.serialize(transparent).} = ref object of Base
    child: Chain[T]
proc write(x: Chain[int]) {.raises: SerdeFailure.} =
  var w = default(PackedWriter)
  discard encode(w, x)
NIM
reject outerUnion 'deserialize cannot structurally traverse union Row; write a manual whole-value projection' <<'NIM'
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
  Part {.flattenable.} = object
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
  Part[T] {.flattenable.} = object
    when T is bool: flag: T
    else: token {.defaultValue: 17, aliases("pin").}: T
  Row[T] {.deserialize.} = object
    pin: T
    part {.flatten.}: Part[T]
var d = reader([])
discard decode(d, Row[int])
NIM
reject mutualReaders 'deserialize cycle' <<'NIM'
import sersir, packed
type
  A[T] {.deserialize(transparent).} = ref object
    b: B[T]
  B[T] {.deserialize(transparent).} = ref object
    a: A[T]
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
  A {.serialize(transparent).} = ref object
    b: B
  B {.serialize(transparent).} = ref object
    back: A
    value {.skipSerializing.}: int
proc write(x: A) {.raises: SerdeFailure.} =
  var w = default(PackedWriter)
  discard encode(w, x)
NIM
reject duplicateVia 'sersir: duplicate pragma via on X' <<'NIM'
import sersir, packed
type X {.deserialize(via(int), via(string)).} = object
  n: int
var d = reader([])
discard decode(d, X)
NIM
reject mixedViaWith 'sersir: conflicting node strategies: with cannot be combined with via on X.n' <<'NIM'
import sersir, packed
type C = object
type X {.serialize.} = object
  n {.via(int), with(C).}: int
var w: PackedWriter
discard encode(w, X(n: 1))
NIM
reject widerEffectViaRead 'cannot leave a routine that raises' <<'NIM'
import sersir, packed
proc fromWire(x: int; t: typedesc[int]): int {.raises.} =
  raise ValueError
type X {.deserialize.} = object
  n {.via(int).}: int
var d = reader([])
discard decode(d, X)
NIM
reject selfRead 'sersir: cyclic via conversion on X' <<'NIM'
import sersir, packed
type X {.deserialize(via(X)).} = object
  n: int
func fromWire(x: X; t: typedesc[X]): X = x
var d = reader([])
discard decode(d, X)
NIM
reject selfWrite 'sersir: cyclic via conversion on X' <<'NIM'
import sersir, packed
type X {.serialize(via(X)).} = object
  n: int
func toWire(x: X; w: typedesc[X]): X = x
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
type X {.deserialize(via(int)).} = object
  n {.validate(positive).}: int
var d = reader([])
discard decode(d, X)
NIM
reject selfTransparentRead 'sersir: conflicting node strategies on Id.n: transparent participant cannot also use with or via' <<'NIM'
import sersir, packed
type Id {.deserialize(transparent).} = object
  n {.via(Id).}: int
var d = reader([1'u8])
discard decode(d, Id)
NIM
reject selfTransparentWrite 'sersir: conflicting node strategies on Id.n: transparent participant cannot also use with or via' <<'NIM'
import sersir, packed
type Id {.serialize(transparent).} = object
  n {.via(Id).}: int
var w = PackedWriter()
discard encode(w, Id(n: 1))
NIM
reject recursiveOptionRead 'sersir: cyclic via conversion on Id' <<'NIM'
import sersir, packed, std/opt
type Id {.deserialize(via(Opt[Opt[Id]])).} = object
  n: int
func fromWire(x: Opt[Opt[Id]]; t: typedesc[Id]): Id = Id(n: 1)
var d = reader([1'u8])
discard decode(d, Id)
NIM
reject recursiveOptionWrite 'sersir: cyclic via conversion on Id' <<'NIM'
import sersir, packed, std/opt
type Id {.serialize(via(Opt[Id])).} = object
  n: int
func toWire(x: Id; w: typedesc[Opt[Id]]): Opt[Id] = some(x)
var w: PackedWriter
discard encode(w, Id(n: 1))
NIM
reject variantExpansionLimit 'sersir: variant constructor expansion exceeds limit (4096) on TooWide' <<'NIM'
import sersir, named
type TooWide {.serde.} = object
  case f0: bool
  of true: v0: int
  else: discard
  case f1: bool
  of true: v1: int
  else: discard
  case f2: bool
  of true: v2: int
  else: discard
  case f3: bool
  of true: v3: int
  else: discard
  case f4: bool
  of true: v4: int
  else: discard
  case f5: bool
  of true: v5: int
  else: discard
  case f6: bool
  of true: v6: int
  else: discard
  case f7: bool
  of true: v7: int
  else: discard
  case f8: bool
  of true: v8: int
  else: discard
  case f9: bool
  of true: v9: int
  else: discard
  case f10: bool
  of true: v10: int
  else: discard
  case f11: bool
  of true: v11: int
  else: discard
  case f12: bool
  of true: v12: int
  else: discard
var d = script(@[], @[])
discard decode(d, TooWide)
NIM

# S02 (A06): duplicate enum string representations must reject the entire default mapping
# before first operation (root without derive, write-only, field, collection, selector, holey, alias).
reject enumDupRootWrite 'sersir: duplicate enum string representation "item" on BadEnum (dupA, dupB); define an explicit enum codec' <<'NIM'
import sersir, packed
type BadEnum = enum
  ok = "ok"
  dupA = "item"
  dupB = "item"
var w: PackedWriter
discard encode(w, ok)
NIM
reject enumDupRootRead 'sersir: duplicate enum string representation "item" on BadEnum (dupA, dupB); define an explicit enum codec' <<'NIM'
import sersir, packed
type BadEnum = enum
  ok = "ok"
  dupA = "item"
  dupB = "item"
var r = reader([])
discard decode(r, BadEnum)
NIM
reject enumDupFieldWrite 'sersir: duplicate enum string representation "item" on BadEnum (first, second); define an explicit enum codec' <<'NIM'
import sersir, packed
type
  BadEnum = enum
    first = "item"
    second = "item"
  Row {.serialize.} = object
    tag: BadEnum
var w: PackedWriter
discard encode(w, Row(tag: first))
NIM
reject enumDupFieldRead 'sersir: duplicate enum string representation "item" on BadEnum (first, second); define an explicit enum codec' <<'NIM'
import sersir, packed
type
  BadEnum = enum
    first = "item"
    second = "item"
  Row {.serde.} = object
    tag: BadEnum
var r = reader([])
discard decode(r, Row)
NIM
reject enumDupCollectionWrite 'sersir: duplicate enum string representation "item" on BadEnum (first, second); define an explicit enum codec' <<'NIM'
import sersir, packed
type BadEnum = enum
  first = "item"
  second = "item"
var w: PackedWriter
discard encode(w, @[first])
NIM
reject enumDupCollectionRead 'sersir: duplicate enum string representation "item" on BadEnum (first, second); define an explicit enum codec' <<'NIM'
import sersir, packed
type BadEnum = enum
  first = "item"
  second = "item"
var r = reader([])
discard decode(r, seq[BadEnum])
NIM
reject enumDupSelectorWrite 'sersir: duplicate enum string representation "item" on BadEnum (first, second); define an explicit enum codec' <<'NIM'
import sersir, packed
type
  BadEnum = enum
    first = "item"
    second = "item"
  Tagged {.serde.} = object
    case kind: BadEnum
    of first: a: int
    of second: b: int
var w: PackedWriter
discard encode(w, Tagged(kind: first, a: 1))
NIM
reject enumDupSelectorRead 'sersir: duplicate enum string representation "item" on BadEnum (first, second); define an explicit enum codec' <<'NIM'
import sersir, packed
type
  BadEnum = enum
    first = "item"
    second = "item"
  Tagged {.serde.} = object
    case kind: BadEnum
    of first: a: int
    of second: b: int
var r = reader([])
discard decode(r, Tagged)
NIM
reject enumDupImplicitVsExplicit 'sersir: duplicate enum string representation "beta" on Sneaky (alpha, beta); define an explicit enum codec' <<'NIM'
import sersir, packed
type Sneaky = enum
  alpha = "beta"
  beta
var w: PackedWriter
discard encode(w, alpha)
NIM
reject enumDupHoley 'sersir: duplicate enum string representation "item" on BadHoley (a, b); define an explicit enum codec' <<'NIM'
import sersir, packed
type BadHoley = enum
  a = (1, "item")
  b = (5, "item")
var w: PackedWriter
discard encode(w, a)
NIM
reject enumDupCustomDollar 'sersir: duplicate enum string representation "item" on BadDollar (a, b); define an explicit enum codec' <<'NIM'
import sersir, packed
type BadDollar = enum
  a = "item"
  b = "item"
func `$`(x: BadDollar): string =
  case x
  of a: "one"
  of b: "two"
var w: PackedWriter
discard encode(w, a)
NIM
reject enumDupAlias 'sersir: duplicate enum string representation "item" on BadEnum (a, b); define an explicit enum codec' <<'NIM'
import sersir, packed
type
  BadEnum = enum
    a = "item"
    b = "item"
  BadAlias = BadEnum
var r = reader([])
discard decode(r, BadAlias)
NIM

# S03b/S04: A08 (alias policy restrictions + foreign pragma permutations; Nimony resolves
# aliases to their target before plugins run, so alias pragmas never opt a type in)
reject aliasPolicyRename 'Type mismatch' <<'NIM'
import sersir, packed
type
  Data* = object
    userId*: int
  Alias* {.serde(renameAll(SnakeCase)).} = Data
var w: PackedWriter
discard encode(w, Alias(userId: 1))
NIM
reject aliasPolicySerdeFirst 'Type mismatch' <<'NIM'
import sersir, packed
template foreignTag() {.pragma.}
type
  Data* = object
    id*: int
  Alias* {.serde, foreignTag.} = Data
var w: PackedWriter
discard encode(w, Alias(id: 1))
NIM
reject aliasPolicyForeignFirst 'Type mismatch' <<'NIM'
import sersir, packed
template foreignTag() {.pragma.}
type
  Data* = object
    id*: int
  Alias* {.foreignTag, serde.} = Data
var w: PackedWriter
discard encode(w, Alias(id: 1))
NIM
reject aliasGenericPolicy 'Type mismatch' <<'NIM'
import sersir, packed
type
  Box*[T] = object
    item*: T
  BoxAlias*[T] {.serde.} = Box[T]
var w: PackedWriter
discard encode(w, BoxAlias[int](item: 1))
NIM
reject aliasRefPolicy 'Type mismatch' <<'NIM'
import sersir, packed
type
  Data* {.serde.} = object
    id*: int
  RefAlias* {.serde(renameAll(SnakeCase)).} = ref Data
var w: PackedWriter
discard encode(w, RefAlias(id: 1))
NIM

# S03b: A09 (duplicate owner markers)
reject dupGroupedOwner 'sersir: conflicting mode marker serialize on User' <<'NIM'
import sersir, packed
type User {.serde(serialize).} = object
  id: int
var w: PackedWriter
discard encode(w, User(id: 1))
NIM

# S03b: A10 & A47 (D2 exported model private field without policy, directional skips, included misuse)
reject d2PublicWrite 'sersir: private field Model.secret on public boundary requires an explicit owner policy' <<'NIM'
import sersir, packed
type Model* {.serde.} = object
  number*: int
  secret: int
var w: PackedWriter
discard encode(w, Model(number: 7, secret: 5))
NIM
reject d2PublicRead 'sersir: private field Model.secret on public boundary requires an explicit owner policy' <<'NIM'
import sersir, packed
type Model* {.serde.} = object
  number*: int
  secret: int
var r = reader(@[7'u8, 5])
discard decode(r, Model)
NIM
reject d2DirectionalReadLeak 'sersir: private field Model.secret on public boundary requires an explicit owner policy' <<'NIM'
import sersir, named
type Model* {.deserialize.} = object
  number*: int
  secret: int
var r = script(@["number", "secret"], @[7, 5])
discard decode(r, Model)
NIM
reject d2DirectionalWriteLeak 'sersir: private field Model.secret on public boundary requires an explicit owner policy' <<'NIM'
import sersir, named
type Model* {.serialize.} = object
  number*: int
  secret: int
var w: KeyWriter
discard encode(w, Model(number: 7, secret: 5))
NIM
reject d2IncludedOnExported 'sersir: included applies only to private fields on Model.number' <<'NIM'
import sersir, packed
type Model* {.serde.} = object
  number* {.included.}: int
var w: PackedWriter
discard encode(w, Model(number: 1))
NIM
reject d2IncludedOnType 'sersir: misplaced pragma included on Model' <<'NIM'
import sersir, packed
type Model* {.serde(included).} = object
  number*: int
var w: PackedWriter
discard encode(w, Model(number: 1))
NIM
reject d2IncludedWithSkipped 'sersir: included cannot be combined with skipPrivate or skip annotations on Model.secret' <<'NIM'
import sersir, packed
type Model* {.serde.} = object
  number*: int
  secret {.included, skipped.}: int
var w: PackedWriter
discard encode(w, Model(number: 1, secret: 2))
NIM
reject d2IncludedWithSkipPrivate 'sersir: included cannot be combined with skipPrivate or skip annotations on Model.secret' <<'NIM'
import sersir, packed
type Model* {.serde(skipPrivate).} = object
  number*: int
  secret {.included.}: int
var w: PackedWriter
discard encode(w, Model(number: 1, secret: 2))
NIM

# S03b: §06 direct client field read & constructor rejection even when included
reject clientDirectRead "undeclared field: 'secret' for type WithIncluded" <<'NIM'
import privacybridge
let m = makeIncluded()
discard m.secret
NIM
reject clientDirectCtor "undeclared field: 'secret' for type WithIncluded" <<'NIM'
import privacybridge
discard WithIncluded(number: 7, secret: 5)
NIM

# S03b: A54 (foreign unmarked specialization cannot be serialized by client)
reject foreignUnmarkedBox 'Type mismatch' <<'NIM'
import sersir, packed
from privacyowner import UnmarkedBox
var w: PackedWriter
discard encode(w, UnmarkedBox[int](item: 1))
NIM

# S03b: A56 (exported ref object, generic ref object, active generic when, case branches)
reject a56PublicRef 'sersir: private field PublicRefBad.secret on public boundary requires an explicit owner policy' <<'NIM'
import sersir, packed
import privacybridge
var r = reader(@[1'u8, 2])
discard decode(r, PublicRefBad)
NIM
reject a56PublicRefBox 'sersir: private field PublicRefBoxBad.secret on public boundary requires an explicit owner policy' <<'NIM'
import sersir, packed
import privacybridge
var r = reader(@[1'u8, 2])
discard decode(r, PublicRefBoxBad[int])
NIM
reject a56PublicWhenActive 'sersir: private field PublicWhenBox.intSecret on public boundary requires an explicit owner policy' <<'NIM'
import sersir, packed
import privacybridge
var r = reader(@[1'u8, 2])
discard decode(r, PublicWhenBox[int])
NIM
reject a56CaseBranch 'sersir: private field PublicCase.branchSecret on public boundary requires an explicit owner policy' <<'NIM'
import sersir, packed
type PublicCase* {.serde.} = object
  case flag*: bool
  of true: branchSecret: int
  else: discard
var w: PackedWriter
discard encode(w, PublicCase(flag: false))
NIM
reject a56SumBranch 'sersir: private field PublicSum.secret on public boundary requires an explicit owner policy' <<'NIM'
import sersir, packed
type PublicSum* {.serde.} = object
  case
  of A: secret: int
  of B: ok*: int
var w: PackedWriter
discard encode(w, PublicSum.B(ok: 1))
NIM
reject a56OwnerPublicRef 'sersir: private field PublicRef.secret on public boundary requires an explicit owner policy' <<'NIM'
import sersir, packed
type PublicRef* {.serde.} = ref object
  id*: int
  secret: int
var w: PackedWriter
discard encode(w, PublicRef(id: 1, secret: 2))
NIM
reject a56OwnerPublicBox 'sersir: private field PublicBox.secret on public boundary requires an explicit owner policy' <<'NIM'
import sersir, packed
type PublicBox*[T] {.serde.} = object
  item*: T
  secret: int
var w: PackedWriter
discard encode(w, PublicBox[int](item: 1, secret: 2))
NIM
reject a56OwnerPublicRefBox 'sersir: private field PublicRefBox.secret on public boundary requires an explicit owner policy' <<'NIM'
import sersir, packed
type PublicRefBox*[T] {.serde.} = ref object
  item*: T
  secret: int
var w: PackedWriter
discard encode(w, PublicRefBox[int](item: 1, secret: 2))
NIM
reject a56OwnerPublicWhenActive 'sersir: private field PublicWhenBox.intSecret on public boundary requires an explicit owner policy' <<'NIM'
import sersir, packed
type PublicWhenBox*[T] {.serde.} = object
  item*: T
  when T is int:
    intSecret: int
  else:
    otherSecret {.skipped.}: string
var w: PackedWriter
discard encode(w, PublicWhenBox[int](item: 1, intSecret: 2))
NIM

# S03b: A57 (D2+ public boundary propagation: private base, alias, direct/seq/Opt/flatten, both orders, external client)
reject a57PrivateBase 'sersir: private field BareBaseNoPolicy.cache on public boundary requires an explicit owner policy' <<'NIM'
import sersir, packed
import privacybridge
var r = reader(@[1'u8, 97, 2])
discard decode(r, ChildOfBareBase)
NIM
reject a57PrivateBaseInOwner 'sersir: private field Base.cache on public boundary requires an explicit owner policy' <<'NIM'
import sersir, packed
type
  Base = object of RootObj
    cache: string
  PublicChild* {.serde(skipPrivate).} = object of Base
    id*: int
var w: PackedWriter
discard encode(w, PublicChild(cache: "x", id: 1))
NIM
reject a57EnvelopeDirect 'sersir: private field Hidden.cache on public boundary (reached via EnvelopeBadDirect.h)' <<'NIM'
import sersir, packed
import privacybridge
runLocalHidden()
var r = reader(@[1'u8, 1, 97])
discard decode(r, EnvelopeBadDirect)
NIM
reject a57EnvelopeSeq 'sersir: private field Hidden.cache on public boundary (reached via EnvelopeBadSeq.items)' <<'NIM'
import sersir, packed
import privacybridge
runLocalHidden()
var r = reader(@[0'u8])
discard decode(r, EnvelopeBadSeq)
NIM
reject a57EnvelopeOpt 'sersir: private field Hidden.cache on public boundary (reached via EnvelopeBadOpt.maybe)' <<'NIM'
import sersir, packed
import privacybridge
runLocalHidden()
var r = reader(@[0'u8])
discard decode(r, EnvelopeBadOpt)
NIM
reject a57PublicAliasExternal 'sersir: private field Hidden.cache on public boundary requires an explicit owner policy' <<'NIM'
import sersir, packed
import privacybridge
runLocalHidden()
var w: PackedWriter
discard encode(w, makePublicAliasOfHidden())
NIM
reject a57OrderLocalThenEnvelope 'sersir: private field Hidden.cache on public boundary (reached via Envelope.items)' <<'NIM'
import sersir, packed
type
  Hidden {.serde.} = object
    id*: int
    cache: string
  Envelope* {.serde(skipPrivate).} = object
    items*: seq[Hidden]
var w: PackedWriter
discard encode(w, Hidden(id: 1, cache: "local"))
discard encode(w, Envelope(items: @[Hidden(id: 2, cache: "pub")]))
NIM
reject a57OrderEnvelopeThenLocal 'sersir: private field Hidden.cache on public boundary (reached via Envelope.items)' <<'NIM'
import sersir, packed
type
  Hidden {.serde.} = object
    id*: int
    cache: string
  Envelope* {.serde(skipPrivate).} = object
    items*: seq[Hidden]
var w: PackedWriter
discard encode(w, Envelope(items: @[Hidden(id: 2, cache: "pub")]))
discard encode(w, Hidden(id: 1, cache: "local"))
NIM
reject a57RepeatedGenericSpec 'sersir: private field Hidden.cache on public boundary (reached via PublicBox.item)' <<'NIM'
import sersir, packed
type
  Hidden {.serde.} = object
    id*: int
    cache: string
  LocalBox[T] {.serde.} = object
    item*: T
  PublicBox*[T] {.serde.} = object
    item*: T
var w: PackedWriter
discard encode(w, LocalBox[Hidden](item: Hidden(id: 1, cache: "local")))
discard encode(w, PublicBox[Hidden](item: Hidden(id: 2, cache: "pub")))
NIM
reject a57FlattenHidden 'sersir: private field Envelope.flat.cache (owner Hidden) on public boundary requires an explicit owner policy' <<'NIM'
import sersir, packed
type
  Hidden {.flattenable.} = object
    id*: int
    cache: string
  Envelope* {.serde(skipPrivate).} = object
    flat* {.flatten.}: Hidden
var w: PackedWriter
discard encode(w, Envelope(flat: Hidden(id: 1, cache: "x")))
NIM
reject a57PublicAliasExternalDecode 'sersir: private field Hidden.cache on public boundary requires an explicit owner policy' <<'NIM'
import sersir, packed
import privacybridge
runLocalHidden()
var r = reader(@[1'u8, 1, 97])
discard decode(r, PublicAliasOfHidden)
NIM
reject a57PublicAliasExternalBeforeLocal 'sersir: private field Hidden.cache on public boundary requires an explicit owner policy' <<'NIM'
import sersir, packed
import privacybridge
var w: PackedWriter
discard encode(w, makePublicAliasOfHidden())
runLocalHidden()
NIM
reject a57OrderOwnerDirectLocalFirst 'sersir: private field Hidden.cache on public boundary (reached via Envelope.direct)' <<'NIM'
import sersir, packed
type
  Hidden {.serde.} = object
    id*: int
    cache: string
  Envelope* {.serde(skipPrivate).} = object
    direct*: Hidden
var w: PackedWriter
discard encode(w, Hidden(id: 1, cache: "local"))
discard encode(w, Envelope(direct: Hidden(id: 2, cache: "pub")))
NIM
reject a57OrderOwnerDirectEnvelopeFirst 'sersir: private field Hidden.cache on public boundary (reached via Envelope.direct)' <<'NIM'
import sersir, packed
type
  Hidden {.serde.} = object
    id*: int
    cache: string
  Envelope* {.serde(skipPrivate).} = object
    direct*: Hidden
var w: PackedWriter
discard encode(w, Envelope(direct: Hidden(id: 2, cache: "pub")))
discard encode(w, Hidden(id: 1, cache: "local"))
NIM
reject a57OrderOwnerOptLocalFirst 'sersir: private field Hidden.cache on public boundary (reached via Envelope.maybe)' <<'NIM'
import std/opt
import sersir, packed
type
  Hidden {.serde.} = object
    id*: int
    cache: string
  Envelope* {.serde(skipPrivate).} = object
    maybe*: Opt[Hidden]
var w: PackedWriter
discard encode(w, Hidden(id: 1, cache: "local"))
discard encode(w, Envelope(maybe: some(Hidden(id: 2, cache: "pub"))))
NIM
reject a57OrderOwnerOptEnvelopeFirst 'sersir: private field Hidden.cache on public boundary (reached via Envelope.maybe)' <<'NIM'
import std/opt
import sersir, packed
type
  Hidden {.serde.} = object
    id*: int
    cache: string
  Envelope* {.serde(skipPrivate).} = object
    maybe*: Opt[Hidden]
var w: PackedWriter
discard encode(w, Envelope(maybe: some(Hidden(id: 2, cache: "pub"))))
discard encode(w, Hidden(id: 1, cache: "local"))
NIM
reject a57ConditionalSkipStillPublishes 'sersir: private field Hidden.cache on public boundary (reached via Envelope.hidden)' <<'NIM'
import sersir, named
type
  Hidden {.serde.} = object
    id*: int
    cache: string
  Envelope* {.serialize.} = object
    id*: int
    hidden* {.skipSerializeIf(isEmpty).}: Hidden
func isEmpty(h: Hidden): bool = h.id == 0
var w: KeyWriter
discard encode(w, Envelope(id: 1, hidden: Hidden(id: 1, cache: "pub")))
NIM
reject a57TwoHopChain 'sersir: private field Hidden.cache on public boundary (reached via Envelope.items -> Middle.maybe)' <<'NIM'
import std/opt
import sersir, packed
type
  Hidden {.serde.} = object
    id*: int
    cache: string
  Middle {.serde.} = object
    maybe*: Opt[Hidden]
  Envelope* {.serde.} = object
    items*: seq[Middle]
var w: PackedWriter
discard encode(w, Hidden(id: 1, cache: "local"))
discard encode(w, Envelope(items: @[Middle(maybe: some(Hidden(id: 2, cache: "pub")))]))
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
type Row {.serialize.} = object
  a {.skipSerializeIf(zero).}: int
var w: PackedWriter
discard encode(w, Row(a: 0))
NIM
reject proto4PositionalOneSidedSkip 'sersir: this schema requires a named record format' <<'NIM'
import sersir, packed
type Row {.deserialize.} = object
  a {.skipDeserializing, defaultValue: 1.}: int
var d = reader([])
discard decode(d, Row)
NIM
reject proto4PositionalOmitNoneWrite 'sersir: this schema requires a named record format' <<'NIM'
import sersir, packed, std/opt
type Row {.serde.} = object
  id: int
  age {.omitNone.}: Opt[int]
var w: PackedWriter
discard encode(w, Row(id: 1, age: some(25)))
NIM
reject proto4PositionalOmitNoneRead 'sersir: this schema requires a named record format' <<'NIM'
import sersir, packed, std/opt
type Row {.serde.} = object
  id: int
  age {.omitNone.}: Opt[int]
var d = reader([1'u8, 1, 25])
discard decode(d, Row)
NIM

# S09 (A01, A02, A03, A04, A51, A53): local PAIR validation & directional boundaries.
reject pairSkipSerializeIf 'sersir: skipSerializeIf is not allowed in paired schema Row.n; use {.serialize.} for a write-only model' <<'NIM'
import sersir, named
func isZero(x: int): bool = x == 0
type Row {.serde.} = object
  n {.skipSerializeIf(isZero).}: int
var w: KeyWriter
discard encode(w, Row(n: 0))
NIM
reject pairRenameSerialize 'sersir: renameSerialize is not allowed in paired schema Row.n' <<'NIM'
import sersir, named
type Row {.serde.} = object
  n {.renameSerialize("x").}: int
var w: KeyWriter
discard encode(w, Row(n: 1))
NIM
reject pairRenameDeserialize 'sersir: renameDeserialize is not allowed in paired schema Row.n' <<'NIM'
import sersir, named
type Row {.serde.} = object
  n {.renameDeserialize("x").}: int
var r = script(@["x"], @[1])
discard decode(r, Row)
NIM
reject pairSkipSerializing 'sersir: skipSerializing is not allowed in paired schema Row.n' <<'NIM'
import sersir, named
type Row {.serde.} = object
  n {.skipSerializing.}: int
var w: KeyWriter
discard encode(w, Row(n: 1))
NIM
reject pairSkipDeserializing 'sersir: skipDeserializing is not allowed in paired schema Row.n' <<'NIM'
import sersir, named
type Row {.serde.} = object
  n {.skipDeserializing.}: int
var r = script(@[], @[])
discard decode(r, Row)
NIM
reject pairSkipPrivateSerializing 'sersir: skipPrivateSerializing is not allowed in paired schema Row' <<'NIM'
import sersir, named
type Row {.serde(skipPrivateSerializing).} = object
  a*: int
  b: int
var w: KeyWriter
discard encode(w, Row(a: 1, b: 2))
NIM
reject pairSkipPrivateDeserializing 'sersir: skipPrivateDeserializing is not allowed in paired schema Row' <<'NIM'
import sersir, named
type Row {.serde(skipPrivateDeserializing).} = object
  a*: int
  b: int
var r = script(@["a"], @[1])
discard decode(r, Row)
NIM
reject pairConflictingMarkers 'sersir: conflicting mode marker deserialize on Row' <<'NIM'
import sersir, named
type Row {.serialize(deserialize).} = object
  n: int
var w: KeyWriter
discard encode(w, Row(n: 1))
NIM
reject writeOnlyReadPragma 'sersir: skipDeserializing is read-only and not allowed in write-only schema Row.n' <<'NIM'
import sersir, named
type Row {.serialize.} = object
  n {.skipDeserializing.}: int
var w: KeyWriter
discard encode(w, Row(n: 1))
NIM
reject readOnlyWritePragma 'sersir: skipSerializeIf is write-only and not allowed in read-only schema Row.n' <<'NIM'
import sersir, named
func isZero(x: int): bool = x == 0
type Row {.deserialize.} = object
  n {.skipSerializeIf(isZero).}: int
var r = script(@["n"], @[1])
discard decode(r, Row)
NIM
reject pairTransparentTwoFields 'sersir: transparent in paired schema Wrap requires one shared participating field for both directions' <<'NIM'
import sersir, packed
type Wrap {.serde(transparent).} = object
  a: int
  b: int
var w: PackedWriter
discard encode(w, Wrap(a: 1, b: 2))
NIM
reject pairTransparentZeroFields 'sersir: transparent in paired schema Wrap requires one shared participating field for both directions' <<'NIM'
import sersir, packed
type Wrap {.serde(transparent).} = object
  a {.skipped.}: int
var w: PackedWriter
discard encode(w, Wrap(a: 1))
NIM
reject pairWriteOnlyLocalReadConflict 'sersir: duplicate read name: b' <<'NIM'
import sersir
type WriteOnly = object
func recordMode*(w: WriteOnly): NamedLayout = NamedLayout()
proc writeBool*(w: var WriteOnly; v: bool) = discard
proc writeInt*(w: var WriteOnly; v: int64) = discard
proc writeString*(w: var WriteOnly; v: string) = discard
proc writePresence*(w: var WriteOnly; present: bool) = discard
proc beginSeq*(w: var WriteOnly; count: int) = discard
proc writeElement*(w: var WriteOnly; index: ElementPosition) = discard
proc endSeq*(w: var WriteOnly) = discard
proc beginRecord*(w: var WriteOnly; count: int) = discard
proc writeField*(w: var WriteOnly; index: RecordPosition; name: string) = discard
proc endRecord*(w: var WriteOnly) = discard
proc finishWrite*(w: var WriteOnly): int = 0
type Bad {.serde.} = object
  a {.aliases("b").}: int
  b: int
var w: WriteOnly
discard encode(w, Bad(a: 1, b: 2))
NIM
reject pairReadOnlyLocalWriteConflict 'sersir: skipSerializeIf is not allowed in paired schema Bad.a' <<'NIM'
import sersir
type ReadOnly = object
func recordMode*(r: ReadOnly): NamedLayout = NamedLayout()
proc readBool*(r: var ReadOnly): bool = false
proc readInt*(r: var ReadOnly): int64 = 0
proc readString*(r: var ReadOnly): string = ""
proc readPresence*(r: var ReadOnly): bool = false
proc openSeq*(r: var ReadOnly): ContainerSize = ExactCount(length: 0)
proc nextElement*(r: var ReadOnly; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq*(r: var ReadOnly) = discard
proc openRecord*(r: var ReadOnly) = discard
proc nextField*(r: var ReadOnly; index: RecordPosition; count: int): NamedField = NameEnd()
proc closeRecord*(r: var ReadOnly) = discard
proc finishRead*(r: var ReadOnly) = discard
func isZero(x: int): bool = x == 0
type Bad {.serde.} = object
  a {.skipSerializeIf(isZero).}: int
var r: ReadOnly
discard decode(r, Bad)
NIM
reject pairTwoVia 'sersir: duplicate pragma via on Row' <<'NIM'
import sersir, packed
type Row {.serde(via(int), via(string)).} = object
  n: int
var w: PackedWriter
discard encode(w, Row(n: 1))
NIM
reject pairConversionWireMismatchField 'sersir: toWire must return declared wire type on Row.n' <<'NIM'
import sersir, packed
func toWire(x: int; w: typedesc[int]): string = "x"
type Row {.serde.} = object
  n {.via(int).}: int
var w: PackedWriter
discard encode(w, Row(n: 1))
NIM
reject pairConversionWireMismatchModel 'sersir: toWire must return declared wire type on Code' <<'NIM'
import sersir, packed
type Code {.serde(via(int)).} = object
  id: int
func toWire(x: Code; w: typedesc[int]): string = "x"
var w: PackedWriter
discard encode(w, Code(id: 1))
NIM
reject pairConversionBadReadReturn 'sersir: fromWire must return declared target type on Row.n' <<'NIM'
import sersir, packed
func fromWire(x: int; t: typedesc[int]): string = "x"
type Row {.serde.} = object
  n {.via(int).}: int
var r = reader([1'u8])
discard decode(r, Row)
NIM
reject pairNestedReadOnlyDirect 'sersir: paired schema Parent cannot structurally include read-only model Child at Parent.child' <<'NIM'
import sersir, packed
type
  Child {.deserialize.} = object
    id: int
  Parent {.serde.} = object
    child: Child
var r = reader([1'u8])
discard decode(r, Parent)
NIM
reject pairNestedReadOnlySeq 'sersir: paired schema Parent cannot structurally include read-only model Child at Parent.items' <<'NIM'
import sersir, packed
type
  Child {.deserialize.} = object
    id: int
  Parent {.serde.} = object
    items: seq[Child]
var r = reader([0'u8])
discard decode(r, Parent)
NIM
reject pairNestedReadOnlyOpt 'sersir: paired schema Parent cannot structurally include read-only model Child at Parent.maybe' <<'NIM'
import sersir, packed, std/opt
type
  Child {.deserialize.} = object
    id: int
  Parent {.serde.} = object
    maybe: Opt[Child]
var r = reader([0'u8])
discard decode(r, Parent)
NIM
reject pairNestedWriteOnlyFlatten 'sersir: paired schema cannot flatten write-only model Part at Parent.part' <<'NIM'
import sersir, packed
type
  Part {.serialize.} = object
    id: int
  Parent {.serde.} = object
    part {.flatten.}: Part
var w: PackedWriter
discard encode(w, Parent(part: Part(id: 1)))
NIM
reject pairNestedReadOnlyWithManualSerialize 'sersir: paired schema Parent cannot structurally include read-only model Child at Parent.child' <<'NIM'
import sersir, packed
type
  Child {.deserialize.} = object
    id: int
  Parent {.serde.} = object
    child: Child
proc serialize*[S: Serializer](s: var S; c: Child) {.raises: SerdeFailure.} = serialize(s, c.id)
var w: PackedWriter
discard encode(w, Parent(child: Child(id: 1)))
NIM
reject pairNestedReadOnlyBase 'sersir: paired schema cannot inherit from read-only base Base' <<'NIM'
import sersir, packed
type
  Base {.deserialize.} = object of RootObj
    a: int
  Child {.serde.} = object of Base
    b: int
var r = reader([1'u8, 2])
discard decode(r, Child)
NIM
reject pairCodecWrongWriteSig 'Type mismatch' <<'NIM'
import sersir, packed
type
  BadCodec = object
  Row {.serde.} = object
    n {.with(BadCodec).}: int
proc serialize*(s: var PackedWriter; v: string; c: typedesc[BadCodec]) = discard
proc deserialize*[D: Deserializer](d: var D; t: typedesc[int]; c: typedesc[BadCodec]): int {.raises: SerdeFailure.} =
  deserialize(d, int)
var w: PackedWriter
discard encode(w, Row(n: 1))
NIM
reject pairCodecWrongReadSig 'sersir: with codec deserialize must return declared target type on Row.n' <<'NIM'
import sersir, packed
type
  BadCodec = object
  Row {.serde.} = object
    n {.with(BadCodec).}: int
proc serialize*[S: Serializer](s: var S; v: int; c: typedesc[BadCodec]) {.raises: SerdeFailure.} = serialize(s, v)
proc deserialize*(d: var PackedReader; t: typedesc[int]; c: typedesc[BadCodec]): string = "x"
var r = reader([1'u8])
discard decode(r, Row)
NIM

# S10: A72 (narrowed defaultValue grammar & defaultWith restrictions with source location & hint)
reject a72DefaultInfix 'a72DefaultInfix.nim(5, 23) Error: sersir: unsupported defaultValue expression on Row.n; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)' <<'NIM'
import sersir, named
const a = 1
const b = 2
type Row {.serde.} = object
  n {.defaultValue: a + b.}: int
var r = script(@[], @[])
discard decode(r, Row)
NIM
reject a72DefaultCallArgs 'a72DefaultCallArgs.nim(4, 22) Error: sersir: unsupported defaultValue expression on Row.n; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)' <<'NIM'
import sersir, named
func f(x: int): int = x
type Row {.serde.} = object
  n {.defaultValue: f(1).}: int
var r = script(@[], @[])
discard decode(r, Row)
NIM
reject a72DefaultCallZero 'a72DefaultCallZero.nim(4, 22) Error: sersir: unsupported defaultValue expression on Row.n; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)' <<'NIM'
import sersir, named
func f(): int = 1
type Row {.serde.} = object
  n {.defaultValue: f().}: int
var r = script(@[], @[])
discard decode(r, Row)
NIM
reject a72DefaultCtor 'a72DefaultCtor.nim(5, 26) Error: sersir: unsupported defaultValue expression on Row.p; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)' <<'NIM'
import sersir, named
type Point {.serde.} = object
  x: int
type Row {.serde.} = object
  p {.defaultValue: Point(x: 1).}: Point
var r = script(@[], @[])
discard decode(r, Row)
NIM
reject a72DefaultSumCtor 'a72DefaultSumCtor.nim(7, 32) Error: sersir: unsupported defaultValue expression on Row.s; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)' <<'NIM'
import sersir, named
type State {.serde.} = object
  case
  of Wait: discard
  of Start: n: int
type Row {.serde.} = object
  s {.defaultValue: State.Start(n: 4).}: State
var r = script(@[], @[])
discard decode(r, Row)
NIM
reject a72DefaultLambda 'a72DefaultLambda.nim(3, 21) Error: sersir: unsupported defaultValue expression on Row.n; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)' <<'NIM'
import sersir, named
type Row {.serde.} = object
  n {.defaultValue: (proc(): int = 1).}: int
var r = script(@[], @[])
discard decode(r, Row)
NIM
reject a72DefaultStructField 'sersir: unsupported defaultValue expression on Row.n; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)' <<'NIM'
import sersir, named
type Preset = object
  n: int
const settings = Preset(n: 7)
type Row {.serde.} = object
  n {.defaultValue: settings.n.}: int
var r = script(@[], @[])
discard decode(r, Row)
NIM
reject a72DefaultLet 'argument for a `static` parameter must be a constant expression' <<'NIM'
import sersir, named
let runtimeVal = 7
type Row {.serde.} = object
  n {.defaultValue: runtimeVal.}: int
var r = script(@[], @[])
discard decode(r, Row)
NIM
reject a72DefaultVar 'argument for a `static` parameter must be a constant expression' <<'NIM'
import sersir, named
var runtimeVal = 7
type Row {.serde.} = object
  n {.defaultValue: runtimeVal.}: int
var r = script(@[], @[])
discard decode(r, Row)
NIM
reject a72DefaultType 'sersir: unsupported defaultValue expression on Row.p; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)' <<'NIM'
import sersir, named
type Point {.serde.} = object
  x: int
type Row {.serde.} = object
  p {.defaultValue: Point.}: Point
var r = script(@[], @[])
discard decode(r, Row)
NIM
reject a72DefaultWithConflict 'sersir: defaultWith conflicts with defaultValue on Row.n' <<'NIM'
import sersir, named
func make(): int = 1
type Row {.serde.} = object
  n {.defaultValue: 1, defaultWith(make).}: int
var r = script(@[], @[])
discard decode(r, Row)
NIM
reject a72DefaultWithBareConflict 'sersir: defaultValue conflicts with defaultWith on Row.n' <<'NIM'
import sersir, named
func make(): int = 1
type Row {.serde.} = object
  n {.defaultWith(make), defaultValue.}: int
var r = script(@[], @[])
discard decode(r, Row)
NIM
reject a72DefaultWithInfix 'a72DefaultWithInfix.nim(5, 21) Error: sersir: unsupported defaultWith expression on Row.n; pass a named zero-argument factory (extract a function if needed)' <<'NIM'
import sersir, named
const a = 1
const b = 2
type Row {.serde.} = object
  n {.defaultWith(a + b).}: int
var r = script(@[], @[])
discard decode(r, Row)
NIM
reject a72DefaultWithCallArgs 'a72DefaultWithCallArgs.nim(4, 23) Error: sersir: unsupported defaultWith expression on Row.n; pass a named zero-argument factory (extract a function if needed)' <<'NIM'
import sersir, named
func make(x: int): int = x
type Row {.serde.} = object
  n {.defaultWith(make(1)).}: int
var r = script(@[], @[])
discard decode(r, Row)
NIM
reject a72DefaultWithCallZero 'a72DefaultWithCallZero.nim(4, 23) Error: sersir: unsupported defaultWith expression on Row.n; pass a named zero-argument factory (extract a function if needed)' <<'NIM'
import sersir, named
func make(): int = 1
type Row {.serde.} = object
  n {.defaultWith(make()).}: int
var r = script(@[], @[])
discard decode(r, Row)
NIM
reject a72DefaultWithCtorCall 'a72DefaultWithCtorCall.nim(5, 24) Error: sersir: unsupported defaultWith expression on Row.p; pass a named zero-argument factory (extract a function if needed)' <<'NIM'
import sersir, named
type Point {.serde.} = object
  x: int
type Row {.serde.} = object
  p {.defaultWith(Point(x: 1)).}: Point
var r = script(@[], @[])
discard decode(r, Row)
NIM
reject a72DefaultWithCtorType 'a72DefaultWithCtorType.nim(5, 19) Error: sersir: unsupported defaultWith expression (defaultWith(Point) on Row.p); pass a named zero-argument factory, not a type constructor (extract a function if needed)' <<'NIM'
import sersir, named
type Point {.serde.} = object
  x: int
type Row {.serde.} = object
  p {.defaultWith(Point).}: Point
var r = script(@[], @[])
discard decode(r, Row)
NIM
reject a72DefaultWithLambda 'a72DefaultWithLambda.nim(3, 23) Error: sersir: unsupported defaultWith expression on Row.n; pass a named zero-argument factory (extract a function if needed)' <<'NIM'
import sersir, named
type Row {.serde.} = object
  n {.defaultWith(proc(): int = 1).}: int
var r = script(@[], @[])
discard decode(r, Row)
NIM

# S04: A11 (removed competing public auto-derivation APIs)
reject s04DeriveSerdeTwo "undeclared identifier: 'deriveSerde'" <<'NIM'
import sersir
type
  A = object
    x: int
  B = object
    y: int
deriveSerde(A, B)
NIM
reject s04DeriveSerdeOne "undeclared identifier: 'deriveSerde'" <<'NIM'
import sersir
type A = object
  x: int
deriveSerde(A)
NIM
reject s04DeriveSerialize "undeclared identifier: 'deriveSerialize'" <<'NIM'
import sersir
type A = object
  x: int
deriveSerialize(A)
NIM
reject s04DeriveDeserialize "undeclared identifier: 'deriveDeserialize'" <<'NIM'
import sersir
type A = object
  x: int
deriveDeserialize(A)
NIM
reject s04Configured "undeclared identifier: 'configured'" <<'NIM'
import sersir
type A = object
  x: int
discard configured(A)
NIM
reject s04SerdeOptions 'expected pragma' <<'NIM'
import sersir
type A {.serdeOptions(skipPrivate).} = object
  x: int
NIM

# S04: A48 / A49 / A58 (3-module access restrictions, foreign private modification, included misuse)
reject s04ClientDirectRead "undeclared field: 'secret' for type ModelIncluded" <<'NIM'
import s04bridge
let m = makeModelIncluded(7, 5)
discard m.secret
NIM
reject s04ClientDirectCtor "undeclared field: 'secret' for type ModelIncluded" <<'NIM'
import s04bridge
discard ModelIncluded(number: 7, secret: 5)
NIM
reject s04ClientSkippedCtor "undeclared field: 'secret' for type ModelSkipped" <<'NIM'
import s04bridge
discard ModelSkipped(number: 7, secret: 5)
NIM
reject s04ClientAliasOverride 'Type mismatch' <<'NIM'
import sersir, packed
import s04bridge
type
  FakeAlias {.serde(skipPrivate).} = ref ModelIncluded
var w: PackedWriter
discard encode(w, FakeAlias())
NIM
reject s04ClientFlattenOpaque 'sersir: cannot flatten OpaquePrivate at Wrap.inner; mark OpaquePrivate with flattenable' <<'NIM'
import sersir, packed
import s04bridge
type Wrap {.serde.} = object
  inner {.flatten.}: OpaquePrivate
var w: PackedWriter
discard encode(w, Wrap(inner: makeOpaque(1, 2)))
NIM
reject s04ClientOpaqueDirectCtor "undeclared field: 'secret' for type OpaquePrivate" <<'NIM'
import s04bridge
discard OpaquePrivate(number: 1, secret: 2)
NIM
reject s04IncludedWithSkipSerializing 'sersir: included cannot be combined with skipPrivate or skip annotations on Model.secret' <<'NIM'
import sersir, named
type Model* {.serialize.} = object
  number*: int
  secret {.included, skipSerializing.}: int
var w: KeyWriter
discard encode(w, Model(number: 1, secret: 2))
NIM
reject s04IncludedWithSkipDeserializing 'sersir: included cannot be combined with skipPrivate or skip annotations on Model.secret' <<'NIM'
import sersir, named
type Model* {.deserialize.} = object
  number*: int
  secret {.included, skipDeserializing.}: int
var r = script(@["number"], @[1])
discard decode(r, Model)
NIM
reject s04IncludedWithSkipPrivateSer 'sersir: included cannot be combined with skipPrivate or skip annotations on Model.secret' <<'NIM'
import sersir, named
type Model* {.serialize(skipPrivateSerializing).} = object
  number*: int
  secret {.included.}: int
var w: KeyWriter
discard encode(w, Model(number: 1, secret: 2))
NIM
reject s04IncludedWithSkipPrivateDeser 'sersir: included cannot be combined with skipPrivate or skip annotations on Model.secret' <<'NIM'
import sersir, named
type Model* {.deserialize(skipPrivateDeserializing).} = object
  number*: int
  secret {.included.}: int
var r = script(@["number"], @[1])
discard decode(r, Model)
NIM

# S04: A55 (unknown option or passing a second type inside grouped owner marker)
reject s04UnknownOptionSerde 'sersir: unknown option noSuchOption on Model' <<'NIM'
import sersir, packed
type Model {.serde(noSuchOption).} = object
  id: int
var w: PackedWriter
discard encode(w, Model(id: 1))
NIM
reject s04SecondTypeOption 'sersir: unknown option Other on Model' <<'NIM'
import sersir, packed
type
  Other = object
    x: int
  Model {.serde(Other).} = object
    id: int
var w: PackedWriter
discard encode(w, Model(id: 1))
NIM
reject s04SecondTypeAfterSkipPrivate 'sersir: unknown option Other on Model' <<'NIM'
import sersir, packed
type
  Other = object
    x: int
  Model {.serde(skipPrivate, Other).} = object
    id: int
var w: PackedWriter
discard encode(w, Model(id: 1))
NIM
reject s04UnknownOptionSerialize 'sersir: unknown option noSuchOption on Model' <<'NIM'
import sersir, packed
type Model {.serialize(noSuchOption).} = object
  id: int
var w: PackedWriter
discard encode(w, Model(id: 1))
NIM
reject s04UnknownOptionDeserialize 'sersir: unknown option noSuchOption on Model' <<'NIM'
import sersir, packed
type Model {.deserialize(noSuchOption).} = object
  id: int
var r = reader(@[1'u8])
discard decode(r, Model)
NIM

# S04: A71 (mixed/duplicate markers and direction-only enforcement)
reject s04DupSerde 'sersir: duplicate owner marker serde on Model' <<'NIM'
import sersir, packed
type Model {.serde(serde).} = object
  id: int
var w: PackedWriter
discard encode(w, Model(id: 1))
NIM
reject s04DupSerialize 'sersir: duplicate owner marker serialize on Model' <<'NIM'
import sersir, packed
type Model {.serialize(serialize).} = object
  id: int
var w: PackedWriter
discard encode(w, Model(id: 1))
NIM
reject s04DupDeserialize 'sersir: duplicate owner marker deserialize on Model' <<'NIM'
import sersir, packed
type Model {.deserialize(deserialize).} = object
  id: int
var r = reader(@[1'u8])
discard decode(r, Model)
NIM
reject s04MixedSerdeDeserialize 'sersir: conflicting mode marker deserialize on Model' <<'NIM'
import sersir, packed
type Model {.serde(deserialize).} = object
  id: int
var w: PackedWriter
discard encode(w, Model(id: 1))
NIM
reject s04MixedSerializeSerde 'sersir: conflicting mode marker serde on Model' <<'NIM'
import sersir, packed
type Model {.serialize(serde).} = object
  id: int
var w: PackedWriter
discard encode(w, Model(id: 1))
NIM
reject s04MixedDeserializeSerialize 'sersir: conflicting mode marker serialize on Model' <<'NIM'
import sersir, packed
type Model {.deserialize(serialize).} = object
  id: int
var r = reader(@[1'u8])
discard decode(r, Model)
NIM
reject s04WriteOnlyDecode 'Type mismatch' <<'NIM'
import sersir, packed
type Model {.serialize(renameAll(SnakeCase), skipPrivate).} = object
  userId*: int
  secret: int
var r = reader(@[1'u8])
discard decode(r, Model)
NIM
reject s04ReadOnlyEncode 'Type mismatch' <<'NIM'
import sersir, packed
type Model {.deserialize(renameAll(SnakeCase), denyUnknownFields).} = object
  userId*: int
var w: PackedWriter
discard encode(w, Model(userId: 1))
NIM
reject s04DroppedSecondNotRead 'Type mismatch' <<'NIM'
import sersir, packed
type Model {.serialize, deserialize.} = object
  id*: int
var r = reader(@[1'u8])
discard decode(r, Model)
NIM
reject s04DroppedSecondNotWrite 'Type mismatch' <<'NIM'
import sersir, packed
type Model {.deserialize, serialize.} = object
  id*: int
var w: PackedWriter
discard encode(w, Model(id: 1))
NIM

# S24: KindReader / peekKind negative checks
reject kindReaderMissingPositional 'Recipient does not match constraint T' <<'NIM'
import sersir, packed
type Recipient = object
  case
  of ChatNumber: number: int64
  of Channel: username: string
proc deserialize*[D: KindReader](d: var D; t: typedesc[Recipient]): Recipient {.raises: SerdeFailure.} =
  case d.peekKind()
  of vkNumber: result = Recipient.ChatNumber(number: deserialize(d, int64))
  of vkString: result = Recipient.Channel(username: deserialize(d, string))
  else: reject(wrongType, "expected chat ID or username")
var d = reader([])
discard decode(d, Recipient)
NIM
reject kindReaderMissingPositionalDirect 'does not match constraint KindReader' <<'NIM'
import sersir, packed
type Recipient = object
  case
  of ChatNumber: number: int64
  of Channel: username: string
proc deserialize*[D: KindReader](d: var D; t: typedesc[Recipient]): Recipient {.raises: SerdeFailure.} =
  case d.peekKind()
  of vkNumber: result = Recipient.ChatNumber(number: deserialize(d, int64))
  of vkString: result = Recipient.Channel(username: deserialize(d, string))
  else: reject(wrongType, "expected chat ID or username")
var d = reader([])
discard deserialize(d, Recipient)
NIM
reject kindReaderMissingNamed 'does not match constraint KindReader' <<'NIM'
import sersir
type MiniNoPeek = object
func recordMode(d: MiniNoPeek): NamedLayout = NamedLayout()
proc readBool(d: var MiniNoPeek): bool = false
proc readInt(d: var MiniNoPeek): int64 = 0
proc readString(d: var MiniNoPeek): string = ""
proc readPresence(d: var MiniNoPeek): bool = false
proc openSeq(d: var MiniNoPeek): ContainerSize = UnknownCount()
proc nextElement(d: var MiniNoPeek; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq(d: var MiniNoPeek) = discard
proc openRecord(d: var MiniNoPeek) = discard
proc nextField(d: var MiniNoPeek; index: RecordPosition; count: int): NamedField = NameEnd()
proc closeRecord(d: var MiniNoPeek) = discard
proc finishRead(d: var MiniNoPeek) = discard
type Recipient = object
  case
  of ChatNumber: number: int64
  of Channel: username: string
proc deserialize*[D: KindReader](d: var D; t: typedesc[Recipient]): Recipient {.raises: SerdeFailure.} =
  case d.peekKind()
  of vkNumber: result = Recipient.ChatNumber(number: deserialize(d, int64))
  of vkString: result = Recipient.Channel(username: deserialize(d, string))
  else: reject(wrongType, "expected chat ID or username")
var d: MiniNoPeek
discard deserialize(d, Recipient)
NIM

# S06 (A13, A14, A15, A105): canonical key collisions with both source locations & paired swap checks.
reject s06AliasHitsCanonical 'sersir: duplicate read name: user_id (first field: Row.userId; conflicting field: Row.other) [s06AliasHitsCanonical.nim(3, 3) vs s06AliasHitsCanonical.nim(4, 3)]' <<'NIM'
import sersir, named
type Row {.serde(renameAll(SnakeCase)).} = object
  userId: int
  other {.aliases("user_id").}: int
var r = script(@[], @[])
discard decode(r, Row)
NIM
reject s06SkippedCollision 'sersir: duplicate read name: legacy (first field: Row.hidden; conflicting field: Row.active) [s06SkippedCollision.nim(3, 3) vs s06SkippedCollision.nim(4, 3)]' <<'NIM'
import sersir, named
type Row {.serde.} = object
  hidden {.skipped, aliases("legacy").}: int
  active {.renamed("legacy").}: int
var r = script(@[], @[])
discard decode(r, Row)
NIM
reject s06TagCollision 'sersir: internal tag conflicts with field Item.value: type [s06TagCollision.nim(2, 6) vs s06TagCollision.nim(5, 5)]' <<'NIM'
import sersir, named
type Item {.serde(tag("type")).} = object
  case
  of A:
    value {.aliases("type").}: int
var r = script(@[], @[])
discard decode(r, Item)
NIM
reject s06CaseBranchCollision 'sersir: duplicate read name: shared (first field: Item.a; conflicting field: Item.b) [s06CaseBranchCollision.nim(4, 12) vs s06CaseBranchCollision.nim(5, 13)]' <<'NIM'
import sersir, named
type Item {.serde.} = object
  case flag: bool
  of true: a {.aliases("shared").}: int
  of false: b {.renamed("shared").}: int
var r = script(@[], @[])
discard decode(r, Item)
NIM
reject s06FlattenCollision 'sersir: duplicate read name: zip (first field: Row.code; conflicting field: Row.addrPart.postalCode) [s06FlattenCollision.nim(6, 5) vs s06FlattenCollision.nim(4, 5)]' <<'NIM'
import sersir, named
type
  Part {.flattenable.} = object
    postalCode {.aliases("zip").}: int
  Row {.serde.} = object
    code {.renamed("zip").}: int
    addrPart {.flatten.}: Part
var r = script(@[], @[])
discard decode(r, Row)
NIM
reject s06DirectionalWriteDup 'sersir: duplicate write name: x (first field: Out.a; conflicting field: Out.b) [s06DirectionalWriteDup.nim(3, 3) vs s06DirectionalWriteDup.nim(4, 3)]' <<'NIM'
import sersir, named
type Out {.serialize.} = object
  a {.renameSerialize("x").}: int
  b {.renameSerialize("x").}: int
var w: KeyWriter
discard encode(w, Out(a: 1, b: 2))
NIM
reject s06DirectionalReadDup 'sersir: duplicate read name: x (first field: Inp.a; conflicting field: Inp.b) [s06DirectionalReadDup.nim(3, 3) vs s06DirectionalReadDup.nim(4, 3)]' <<'NIM'
import sersir, named
type Inp {.deserialize.} = object
  a {.renameDeserialize("x").}: int
  b {.aliases("x").}: int
var r = script(@[], @[])
discard decode(r, Inp)
NIM

# S20 (A21, A62): omitNone restrictions.
reject s20OmitNoneNonOpt 'sersir: omitNone requires an Opt[T] field on Row.n' <<'NIM'
import sersir, named
type Row {.serde.} = object
  n {.omitNone.}: int
var r = script(@[], @[])
discard decode(r, Row)
NIM
reject s20OmitNoneOnType 'sersir: misplaced pragma omitNone on Row' <<'NIM'
import sersir, named, std/opt
type Row {.serde(omitNone).} = object
  age: Opt[int]
var r = script(@[], @[])
discard decode(r, Row)
NIM
reject s20OmitNoneWithDefault 'sersir: defaultValue conflicts with omitNone on Row.age' <<'NIM'
import sersir, named, std/opt
type Row {.serde.} = object
  age {.omitNone, defaultValue.}: Opt[int]
var r = script(@[], @[])
discard decode(r, Row)
NIM
reject s20OmitNoneWithDefaultWith 'sersir: defaultWith conflicts with omitNone on Row.age' <<'NIM'
import sersir, named, std/opt
func makeAge(): Opt[int] = some(1)
type Row {.serde.} = object
  age {.omitNone, defaultWith(makeAge).}: Opt[int]
var r = script(@[], @[])
discard decode(r, Row)
NIM
reject s20OmitNoneWithSkipped 'sersir: omitNone conflicts with skip annotations on Row.age' <<'NIM'
import sersir, named, std/opt
type Row {.serde.} = object
  age {.omitNone, skipped.}: Opt[int]
var r = script(@[], @[])
discard decode(r, Row)
NIM
reject s20OmitNoneTransparent 'sersir: transparent has no field keys; remove flatten, renaming, aliases, omitNone or skipSerializeIf on Wrap.age' <<'NIM'
import sersir, named, std/opt
type Wrap {.serde(transparent).} = object
  age {.omitNone.}: Opt[int]
var r = script(@[], @[])
discard decode(r, Wrap)
NIM
reject s20OmitNoneUntaggedSoleKey 'sersir: untagged branch needs a stable visible key on Item.kind' <<'NIM'
import sersir, named, std/opt
type Item {.serde.} = object
  case kind {.untagged.}: bool
  of true: age {.omitNone.}: Opt[int]
  of false: discard
var r = script(@[], @[])
discard decode(r, Item)
NIM
# S28 variant and untagged key-selection rejects (A63, A78, A81, §13).
reject s28A63OmitNoneNativeUntagged 'sersir: untagged branch needs a stable visible key' <<'NIM'
import sersir, named, std/opt
type Item {.serde(untagged).} = object
  case
  of Present: age {.omitNone.}: Opt[int]
  of Empty: discard
var r = script(@[], @[])
discard decode(r, Item)
NIM
reject s28A63OmitNoneFlattenedNative 'sersir: untagged branch needs a stable visible key' <<'NIM'
import sersir, named, std/opt
type
  OnlyOmit {.serde(flattenable).} = object
    age {.omitNone.}: Opt[int]
  Item {.serde(untagged).} = object
    case
    of Present: data {.flatten.}: OnlyOmit
    of Empty: discard
var r = script(@[], @[])
discard decode(r, Item)
NIM
reject s28A63OmitNoneFlattenedExplicit 'sersir: untagged branch needs a stable visible key' <<'NIM'
import sersir, named, std/opt
type
  OnlyOmit {.serde(flattenable).} = object
    age {.omitNone.}: Opt[int]
  Item {.serde.} = object
    case kind {.untagged.}: bool
    of true: data {.flatten.}: OnlyOmit
    of false: discard
var r = script(@[], @[])
discard decode(r, Item)
NIM
reject s28A78ExplicitBeforeNativeExternal 'sersir: put the native sum before explicit case sections' <<'NIM'
import sersir, named
type Bad {.serde.} = object
  case flag: bool
  of true: x: int
  else: discard
  case
  of Alpha: a: int
  of Beta: discard
var r = script(@[], @[])
discard decode(r, Bad)
NIM
reject s28A78ExplicitBeforeNativeInternal 'sersir: put the native sum before explicit case sections' <<'NIM'
import sersir, named
type Bad {.serde(tag("type")).} = object
  case flag: bool
  of true: x: int
  else: discard
  case
  of Alpha: a: int
  of Beta: discard
var r = script(@[], @[])
discard decode(r, Bad)
NIM
reject s28A78ExplicitBeforeNativeAdjacent 'sersir: put the native sum before explicit case sections' <<'NIM'
import sersir, named
type Bad {.serde(tag("type"), content("data")).} = object
  case flag: bool
  of true: x: int
  else: discard
  case
  of Alpha: a: int
  of Beta: discard
var r = script(@[], @[])
discard decode(r, Bad)
NIM
reject s28A78ExplicitBeforeNativeUntagged 'sersir: put the native sum before explicit case sections' <<'NIM'
import sersir, named
type Bad {.serde(untagged).} = object
  case flag: bool
  of true: x: int
  else: discard
  case
  of Alpha: a: int
  of Beta: discard
var r = script(@[], @[])
discard decode(r, Bad)
NIM
reject s28A78ExplicitBaseBeforeNativeDerived 'sersir: put the native sum before explicit case sections' <<'NIM'
import sersir, named
type
  Base {.serde, inheritable.} = object
    case flag: bool
    of true: x: int
    else: discard
  Derived {.serde.} = object of Base
    case
    of Alpha: a: int
    of Beta: discard
var r = script(@[], @[])
discard decode(r, Derived)
NIM
reject s28A78PositionalAdjacentWrite 'sersir: this schema requires a named record format' <<'NIM'
import sersir, packed
type Adj {.serde(tag("type"), content("data")).} = object
  case
  of A: x: int
  of B: discard
var w: PackedWriter
discard encode(w, Adj.B())
NIM
reject s28A78PositionalAdjacentRead 'sersir: this schema requires a named record format' <<'NIM'
import sersir, packed
type Adj {.serde(tag("type"), content("data")).} = object
  case
  of A: x: int
  of B: discard
var d = reader([])
discard decode(d, Adj)
NIM
reject s28A78PositionalUntaggedWrite 'sersir: this schema requires a named record format' <<'NIM'
import sersir, packed
type Bare {.serde(untagged).} = object
  case
  of A: x: int
  of B: discard
var w: PackedWriter
discard encode(w, Bare.B())
NIM
reject s28A81TwoEmptyNative 'sersir: untagged has multiple empty branches' <<'NIM'
import sersir, named
type Bad {.serde(untagged).} = object
  case
  of A: discard
  of B: discard
var r = script(@[], @[])
discard decode(r, Bad)
NIM
reject s28A81TwoEmptyExplicit 'sersir: untagged has multiple empty branches' <<'NIM'
import sersir, named
type
  K = enum kA, kB, kC
  Bad {.serde.} = object
    case kind {.untagged.}: K
    of kA: discard
    of kB: discard
    of kC: x: int
var r = script(@[], @[])
discard decode(r, Bad)
NIM
reject s28A81OverlapAliasNative 'sersir: duplicate read name: shared' <<'NIM'
import sersir, named
type Bad {.serde(untagged).} = object
  case
  of A: a {.aliases("shared").}: int
  of B: b {.aliases("shared").}: int
var r = script(@[], @[])
discard decode(r, Bad)
NIM
reject s28A81OverlapAliasExplicit 'sersir: duplicate read name: shared' <<'NIM'
import sersir, named
type Bad {.serde.} = object
  case kind {.untagged.}: bool
  of true: a {.aliases("shared").}: int
  of false: b {.aliases("shared").}: int
var r = script(@[], @[])
discard decode(r, Bad)
NIM
reject s28A81SoleDefaultValue 'sersir: untagged branch needs a stable visible key' <<'NIM'
import sersir, named
type Bad {.serde(untagged).} = object
  case
  of A: x {.defaultValue: 1.}: int
  of B: discard
var r = script(@[], @[])
discard decode(r, Bad)
NIM
reject s28A81SoleDefaultWith 'sersir: untagged branch needs a stable visible key' <<'NIM'
import sersir, named
func mk(): int = 1
type Bad {.serde(untagged).} = object
  case
  of A: x {.defaultWith(mk).}: int
  of B: discard
var r = script(@[], @[])
discard decode(r, Bad)
NIM
reject s28A81SoleTypeDefault 'sersir: untagged branch needs a stable visible key' <<'NIM'
import sersir, named
type Bad {.serde(untagged, defaultValue).} = object
  case
  of A: x: int
  of B: discard
var r = script(@[], @[])
discard decode(r, Bad)
NIM
reject s28A81SoleSkipped 'sersir: untagged branch needs a stable visible key' <<'NIM'
import sersir, named
type Bad {.serde(untagged).} = object
  case
  of A: x {.skipped, defaultValue: 1.}: int
  of B: y: int
var r = script(@[], @[])
discard decode(r, Bad)
NIM
reject s28A81SoleSkipSerializeIf 'sersir: untagged branch needs a stable visible key' <<'NIM'
import sersir, named
func isZero(x: int): bool = x == 0
type Bad {.serialize(untagged).} = object
  case
  of A: x {.skipSerializeIf(isZero).}: int
  of B: discard
var w: KeyWriter
discard encode(w, Bad.A(x: 1))
NIM
reject s28A81UntaggedWithTag 'sersir: untagged conflicts with tag' <<'NIM'
import sersir, named
type Bad {.serde(untagged, tag("type")).} = object
  case
  of A: x: int
  of B: discard
var r = script(@[], @[])
discard decode(r, Bad)
NIM
reject s28A81UntaggedWithContent 'sersir: content requires tag' <<'NIM'
import sersir, named
type Bad {.serde(untagged, content("data")).} = object
  case
  of A: x: int
  of B: discard
var r = script(@[], @[])
discard decode(r, Bad)
NIM
reject s28A81UntaggedIntSelector 'sersir: untagged selector must be bool or ordinal enum' <<'NIM'
import sersir, named
type Bad {.serde.} = object
  case kind {.untagged.}: int
  of 0: a: int
  else: b: int
var r = script(@[], @[])
discard decode(r, Bad)
NIM
reject s28A81UntaggedCharSelector 'sersir: untagged selector must be bool or ordinal enum' <<'NIM'
import sersir, named
type Bad {.serde.} = object
  case kind {.untagged.}: char
  of 'a': a: int
  else: b: int
var r = script(@[], @[])
discard decode(r, Bad)
NIM
reject s28A81EmptyTagName 'sersir: tag requires a nonempty string literal' <<'NIM'
import sersir, named
type Bad {.serde(tag("")).} = object
  case
  of A: x: int
  of B: discard
var r = script(@[], @[])
discard decode(r, Bad)
NIM
reject s28A81SameTagContent 'sersir: tag and content require distinct keys' <<'NIM'
import sersir, named
type Bad {.serde(tag("k"), content("k")).} = object
  case
  of A: x: int
  of B: discard
var r = script(@[], @[])
discard decode(r, Bad)
NIM
# S21 flattenable structural export rejects (A26, A27, A50, A69, A82, §14).
reject s21A26NoFlattenable 'sersir: cannot flatten ClosedChild at Host.child; mark ClosedChild with flattenable' <<'NIM'
import sersir, named, flattenowner
type Host {.serde.} = object
  child {.flatten.}: ClosedChild
var r = script(@[], @[])
discard decode(r, Host)
NIM
reject s21A26AliasCannotGrant 'sersir: cannot flatten ClosedChild at Host.child; mark ClosedChild with flattenable' <<'NIM'
import sersir, named, flattenowner
type
  Alias {.flattenable.} = ClosedChild
  Host {.serde.} = object
    child {.flatten.}: Alias
var r = script(@[], @[])
discard decode(r, Host)
NIM
reject s21A26ClosedAliasNoFlattenable 'sersir: cannot flatten ClosedChild at Host.child; mark ClosedChild with flattenable' <<'NIM'
import sersir, named, flattenowner
type Host {.serde.} = object
  child {.flatten.}: ClosedAlias
var r = script(@[], @[])
discard decode(r, Host)
NIM
reject s21A27ConflictParent 'sersir: duplicate write name: postal_code (first field: Host.postal_code; conflicting field: Host.address.postalCode)' <<'NIM'
import sersir, named, flattenowner
type Host {.serde.} = object
  postal_code: string
  address {.flatten.}: Address
var r = script(@[], @[])
discard decode(r, Host)
NIM
reject s21A50ParentPolicyCannotReplaceChild 'sersir: private field Host.part.secret (owner MissingPrivatePolicy) on public boundary requires an explicit owner policy' <<'NIM'
import sersir, named, flattenowner
type Host* {.serde(skipPrivate).} = object
  part* {.flatten.}: MissingPrivatePolicy
var r = script(@[], @[])
discard decode(r, Host)
NIM
reject s21A50InaccessibleBase 'sersir: cannot flatten private field' <<'NIM'
import sersir, named, flattenowner
type
  Child {.serde(flattenable).} = object of OpaqueBase
    x: int
  Host {.serde.} = object
    child {.flatten.}: Child
var r = script(@[], @[])
discard decode(r, Host)
NIM
reject s21A50NoCtorBypass 'undeclared field' <<'NIM'
import flattenowner
discard WithPrivateSkip(label: "x", cache: 1)
NIM
reject s21A69FlattenWithCodec 'sersir: flatten excludes other field annotations on Host.address' <<'NIM'
import sersir, named, flattenowner
type DummyCodec = object
type Host {.serde.} = object
  address {.flatten, with(DummyCodec).}: Address
var r = script(@[], @[])
discard decode(r, Host)
NIM
reject s21A69ChildUnknownPolicy 'sersir: flattenable cannot declare its own unknown-key policy' <<'NIM'
import sersir, named
type
  StrictChild {.serde(flattenable, denyUnknownFields).} = object
    a: int
  Host {.serde.} = object
    child {.flatten.}: StrictChild
var r = script(@[], @[])
discard decode(r, Host)
NIM
reject s21A69ChildModelConversion 'sersir: whole-model with or via excludes record options' <<'NIM'
import sersir, named
func toWire(x: ConvChild; w: typedesc[int]): int = x.a
type
  ConvChild {.serialize(flattenable, via(int)).} = object
    a: int
  Host {.serialize.} = object
    child {.flatten.}: ConvChild
var w: KeyWriter
discard encode(w, Host(child: ConvChild(a: 1)))
NIM
reject s21A82ChildModelValidator 'sersir: flattenable cannot declare a model validator' <<'NIM'
import sersir, named
proc checkChild(x: ValChild) {.raises: SerdeFailure.} = discard
type
  ValChild {.serde(flattenable, validate(checkChild)).} = object
    a: int
  Host {.serde.} = object
    child {.flatten.}: ValChild
var r = script(@[], @[])
discard decode(r, Host)
NIM
reject s21A82FlattenableMisplacedOnField 'sersir: misplaced pragma flattenable' <<'NIM'
import sersir, named
type Host {.serde.} = object
  a {.flattenable.}: int
var r = script(@[], @[])
discard decode(r, Host)
NIM
reject s21A82FlattenableTransparent 'sersir: flattenable conflicts with transparent' <<'NIM'
import sersir, named
type Bad {.serde(flattenable, transparent).} = object
  a: int
var r = script(@[], @[])
discard decode(r, Bad)
NIM
reject s21A82CyclicFlatten 'illegal recursion in type' <<'NIM'
import sersir, named
type
  A {.serde(flattenable).} = object
    b {.flatten.}: B
  B {.serde(flattenable).} = object
    a {.flatten.}: A
var r = script(@[], @[])
discard decode(r, A)
NIM
# S25 direct flatten of native untagged sum rejects (A93, A95, §16).
reject s25A93ParentFieldCollidesChildArm 'sersir: duplicate write name: chat_id (first field: Bad.target.chatId; conflicting field: Bad.chat_id)' <<'NIM'
import sersir, named
type
  Target {.serde(flattenable, untagged, renameAll(SnakeCase)).} = object
    case
    of Common: chatId: int
    of Inline: inlineId: string
  Bad {.serde.} = object
    target {.flatten.}: Target
    chat_id: int
var r = script(@[], @[])
discard decode(r, Bad)
NIM
reject s25A93ParentAliasCollidesChildAlias 'sersir: duplicate read name: cid (first field: Bad.target.chatId; conflicting field: Bad.extra)' <<'NIM'
import sersir, named
type
  Target {.serde(flattenable, untagged, renameAll(SnakeCase)).} = object
    case
    of Common: chatId {.aliases("cid").}: int
    of Inline: inlineId: string
  Bad {.serde.} = object
    target {.flatten.}: Target
    extra {.aliases("cid").}: int
var r = script(@[], @[])
discard decode(r, Bad)
NIM
reject s25A95FlattenExternalSum 'sersir: cannot flatten externally tagged native sum ExtSum at Bad.item; Sersir 1.0 supports flattening only untagged native sums' <<'NIM'
import sersir, named
type
  ExtSum {.serde(flattenable).} = object
    case
    of A: a: int
    of B: b: string
  Bad {.serde.} = object
    item {.flatten.}: ExtSum
var r = script(@[], @[])
discard decode(r, Bad)
NIM
reject s25A95FlattenInternalSum 'sersir: flattenable supports only untagged native sums' <<'NIM'
import sersir, named
type
  IntSum {.serde(flattenable, tag("type")).} = object
    case
    of A: a: int
    of B: b: string
  Bad {.serde.} = object
    item {.flatten.}: IntSum
var r = script(@[], @[])
discard decode(r, Bad)
NIM
reject s25A95FlattenInternalUnmarked 'sersir: cannot flatten internally tagged native sum IntSum at Bad.item; Sersir 1.0 supports flattening only untagged native sums' <<'NIM'
import sersir, named
type
  IntSum {.serde(tag("type")).} = object
    case
    of A: a: int
    of B: b: string
  Bad {.serde.} = object
    item {.flatten.}: IntSum
var r = script(@[], @[])
discard decode(r, Bad)
NIM
reject s25A95FlattenAdjacentUnmarked 'sersir: cannot flatten adjacently tagged native sum AdjSum at Bad.item; Sersir 1.0 supports flattening only untagged native sums' <<'NIM'
import sersir, named
type
  AdjSum {.serde(tag("type"), content("data")).} = object
    case
    of A: a: int
    of B: b: string
  Bad {.serde.} = object
    item {.flatten.}: AdjSum
var r = script(@[], @[])
discard decode(r, Bad)
NIM
reject s25A95UntaggedWithoutFlattenable 'sersir: cannot flatten Target at Bad.item; mark Target with flattenable' <<'NIM'
import sersir, named
type
  Target {.serde(untagged).} = object
    case
    of A: a: int
    of B: b: string
  Bad {.serde.} = object
    item {.flatten.}: Target
var r = script(@[], @[])
discard decode(r, Bad)
NIM
reject s25A95PositionalFlatUntaggedWrite 'sersir: this schema requires a named record format' <<'NIM'
import sersir, packed
type
  Target {.serde(flattenable, untagged).} = object
    case
    of A: a: int
    of B: b: string
  Host {.serde.} = object
    item {.flatten.}: Target
    text: string
var w: PackedWriter
discard encode(w, Host(item: Target.A(a: 1), text: "hi"))
NIM
reject s25A95PositionalFlatUntaggedRead 'sersir: this schema requires a named record format' <<'NIM'
import sersir, packed
type
  Target {.serde(flattenable, untagged).} = object
    case
    of A: a: int
    of B: b: string
  Host {.serde.} = object
    item {.flatten.}: Target
    text: string
var d = reader([])
discard decode(d, Host)
NIM
# S07 (A36): onUnknownKeys takes strictly report(key: string) and cannot combine with denyUnknownFields or transparent.
reject s07TwoArgCallbackOnRef 'too few arguments' <<'NIM'
import sersir, named
proc cb(model, key: string) = discard
type Node {.serde(onUnknownKeys(cb)).} = ref object
  id: int
var r = script(@[], @[])
discard decode(r, Node)
NIM
reject s07DenyAndCallbackRef 'denyUnknownFields cannot be combined with onUnknownKeys' <<'NIM'
import sersir, named
proc cb(key: string) = discard
type Node {.serde(denyUnknownFields, onUnknownKeys(cb)).} = ref object
  id: int
var r = script(@[], @[])
discard decode(r, Node)
NIM
reject s07CallbackOnTransparent 'transparent has no keys; remove record naming and unknown-key options on Wrap' <<'NIM'
import sersir, named
proc cb(key: string) = discard
type Wrap {.serde(transparent, onUnknownKeys(cb)).} = object
  id: int
var r = script(@[], @[])
discard decode(r, Wrap)
NIM
# S23 (§24, A73-A77): removed legacy pragmas, with(C)/via(W) signatures/effects/ownership,
# strategy mutual exclusion, and multi-hop static via cycle rejection.
reject s23RemovedSerializeWith 'expected pragma' <<'NIM'
import sersir, packed
proc put[S: Serializer](v: int; s: var S) = discard
type Row {.serialize.} = object
  n {.serializeWith(put).}: int
var w: PackedWriter
discard encode(w, Row(n: 1))
NIM
reject s23RemovedDeserializeWith 'expected pragma' <<'NIM'
import sersir, packed
proc get[D: Deserializer](d: var D): int = 0
type Row {.deserialize.} = object
  n {.deserializeWith(get).}: int
var r = reader([])
discard decode(r, Row)
NIM
reject s23RemovedDeserWith 'expected pragma' <<'NIM'
import sersir, packed
type C = object
type Row {.serde.} = object
  n {.deserWith(C).}: int
var w: PackedWriter
discard encode(w, Row(n: 1))
NIM
reject s23RemovedFromWire 'expected pragma' <<'NIM'
import sersir, packed
func f(x: int): int = x
type Row {.deserialize.} = object
  n {.fromWire(int, f).}: int
var r = reader([])
discard decode(r, Row)
NIM
reject s23RemovedTryFrom 'expected pragma' <<'NIM'
import sersir, packed
proc f(x: int): int {.raises: SerdeFailure.} = x
type Row {.deserialize.} = object
  n {.tryFrom(int, f).}: int
var r = reader([])
discard decode(r, Row)
NIM
reject s23RemovedInto 'expected pragma' <<'NIM'
import sersir, packed
func f(x: int): int = x
type Row {.serialize.} = object
  n {.into(f).}: int
var w: PackedWriter
discard encode(w, Row(n: 1))
NIM
reject s23RemovedTryInto 'expected pragma' <<'NIM'
import sersir, packed
proc f(x: int): int {.raises: SerdeFailure.} = x
type Row {.serialize.} = object
  n {.tryInto(f).}: int
var w: PackedWriter
discard encode(w, Row(n: 1))
NIM
reject s23RemovedModelFromWire 'sersir: unknown option fromWire on Row' <<'NIM'
import sersir, packed
func f(x: int): int = x
type Row {.deserialize(fromWire(int, f)).} = object
  n: int
var r = reader([])
discard decode(r, Row)
NIM
reject s23RemovedModelInto 'sersir: unknown option into on Row' <<'NIM'
import sersir, packed
func f(x: int): int = x
type Row {.serialize(into(f)).} = object
  n: int
var w: PackedWriter
discard encode(w, Row(n: 1))
NIM
reject s23ViaWiderEffectWrite 'cannot leave a routine that raises' <<'NIM'
import sersir, packed
type Box {.serialize(via(int)).} = object
  n: int
proc toWire(x: Box; w: typedesc[int]): int {.raises.} =
  raise ValueError
var w: PackedWriter
discard encode(w, Box(n: 1))
NIM
rejectCompile() {
  file="$tmp/$1.nim"
  cat > "$file"
  if run c "$file" > "$tmp/log" 2>&1 || ! grep -Fq "$2" "$tmp/log"; then
    echo "Expected diagnostic for $1: $2" >&2
    cat "$tmp/log" >&2
    exit 1
  fi
  echo "rejected $1"
}
rejectCompile s23ViaNonCopyableSinkWrite "is not available" <<'NIM'
import sersir, packed
type
  NoCopy = object
    n: int
  Row {.serialize.} = object
    item {.via(int).}: NoCopy
proc `=copy`(dest: var NoCopy; src: NoCopy) {.error.}
proc `=dup`(src: NoCopy): NoCopy {.error.}
func toWire(x: sink NoCopy; w: typedesc[int]): int = x.n
var w: PackedWriter
let row = Row(item: NoCopy(n: 1))
try: serialize(w, row)
except SerdeFailure: discard
discard row.item.n
NIM
reject s23ViaAmbiguousWrite 'ambiguous call' <<'NIM'
import sersir, packed
type Box {.serialize(via(int)).} = object
  n: int
func toWire(x: Box; w: typedesc[int]): int = x.n
func toWire(x: Box; w: typedesc[int]): int = x.n + 1
var w: PackedWriter
discard encode(w, Box(n: 1))
NIM
reject s23ViaNonType 'sersir: unsupported via expression on Row.n' <<'NIM'
import sersir, packed
type Row {.serialize.} = object
  n {.via(42).}: int
var w: PackedWriter
discard encode(w, Row(n: 1))
NIM
reject s23WithNonType 'sersir: unsupported with expression on Row.n' <<'NIM'
import sersir, packed
type Row {.serialize.} = object
  n {.with(42).}: int
var w: PackedWriter
discard encode(w, Row(n: 1))
NIM
reject s23ModelTransparentAndWith 'sersir: conflicting node strategies: transparent cannot be combined with with or via on Row' <<'NIM'
import sersir, packed
type C = object
type Row {.serde(transparent, with(C)).} = object
  n: int
var w: PackedWriter
discard encode(w, Row(n: 1))
NIM
reject s23ModelTransparentAndVia 'sersir: conflicting node strategies: transparent cannot be combined with with or via on Row' <<'NIM'
import sersir, packed
type Row {.serde(transparent, via(int)).} = object
  n: int
var w: PackedWriter
discard encode(w, Row(n: 1))
NIM
reject s23ModelWithAndVia 'sersir: conflicting node strategies: with cannot be combined with via on Row' <<'NIM'
import sersir, packed
type C = object
type Row {.serde(with(C), via(int)).} = object
  n: int
var w: PackedWriter
discard encode(w, Row(n: 1))
NIM
reject s23FieldFlattenAndWith 'sersir: flatten excludes other field annotations on Row.part' <<'NIM'
import sersir, packed
type
  C = object
  Part = object
    a: int
  Row {.serde.} = object
    part {.flatten, with(C).}: Part
var w: PackedWriter
discard encode(w, Row(part: Part(a: 1)))
NIM
reject s23FieldFlattenAndVia 'sersir: flatten excludes other field annotations on Row.part' <<'NIM'
import sersir, packed
type
  Part = object
    a: int
  Row {.serde.} = object
    part {.flatten, via(int).}: Part
var w: PackedWriter
discard encode(w, Row(part: Part(a: 1)))
NIM
reject s23TransparentFieldWith 'sersir: conflicting node strategies on Wrap.n: transparent participant cannot also use with or via' <<'NIM'
import sersir, packed
type
  C = object
  Wrap {.serde(transparent).} = object
    n {.with(C).}: int
var w: PackedWriter
discard encode(w, Wrap(n: 1))
NIM
reject s23FlattenWholeWith 'sersir: cannot flatten a converted or custom-codec model on Row.part' <<'NIM'
import sersir, packed
type
  C = object
  Part {.serde(with(C)).} = object
    a: int
  Row {.serde.} = object
    part {.flatten.}: Part
var w: PackedWriter
discard encode(w, Row(part: Part(a: 1)))
NIM
reject s23FlattenWholeVia 'sersir: cannot flatten a converted or custom-codec model on Row.part' <<'NIM'
import sersir, packed
type
  Part {.serde(via(int)).} = object
    a: int
  Row {.serde.} = object
    part {.flatten.}: Part
var w: PackedWriter
discard encode(w, Row(part: Part(a: 1)))
NIM
reject s23ModelWithRecordOption 'sersir: whole-model with or via excludes record options on Row' <<'NIM'
import sersir, packed
type
  C = object
  Row {.serde(with(C), renameAll(SnakeCase)).} = object
    a: int
var w: PackedWriter
discard encode(w, Row(a: 1))
NIM
reject s23ModelWithFieldAnnotation 'sersir: model conversions exclude field annotations on Row' <<'NIM'
import sersir, packed
type
  C = object
  Row {.serde(with(C)).} = object
    a {.renamed("x").}: int
var w: PackedWriter
discard encode(w, Row(a: 1))
NIM
reject s23WithSkipped 'sersir: with conflicts with skip annotations on Row.a' <<'NIM'
import sersir, packed
type
  C = object
  Row {.serde.} = object
    a {.with(C), skipped.}: int
var w: PackedWriter
discard encode(w, Row(a: 1))
NIM
reject s23ViaCycleTwoHopWrite 'sersir: cyclic via conversion on A' <<'NIM'
import sersir, packed
type
  A {.serde(via(B)).} = object
    n: int
  B {.serde(via(A)).} = object
    n: int
func toWire(x: A; w: typedesc[B]): B = B(n: x.n)
func toWire(x: B; w: typedesc[A]): A = A(n: x.n)
var w: PackedWriter
discard encode(w, A(n: 1))
NIM
reject s23ViaCycleTwoHopRead 'sersir: cyclic via conversion on A' <<'NIM'
import sersir, packed
type
  A {.serde(via(B)).} = object
    n: int
  B {.serde(via(A)).} = object
    n: int
func fromWire(x: B; t: typedesc[A]): A = A(n: x.n)
func fromWire(x: A; t: typedesc[B]): B = B(n: x.n)
var r = reader([1'u8])
discard decode(r, A)
NIM
reject s23ViaCycleThreeHop 'sersir: cyclic via conversion on A' <<'NIM'
import sersir, packed
type
  A {.serialize(via(B)).} = object
    n: int
  B {.serialize(via(C)).} = object
    n: int
  C {.serialize(via(A)).} = object
    n: int
func toWire(x: A; w: typedesc[B]): B = B(n: x.n)
func toWire(x: B; w: typedesc[C]): C = C(n: x.n)
func toWire(x: C; w: typedesc[A]): A = A(n: x.n)
var w: PackedWriter
discard encode(w, A(n: 1))
NIM
reject s23ViaCycleThroughTransparent 'sersir: cyclic via conversion on A' <<'NIM'
import sersir, packed
type
  A {.serialize(via(B)).} = object
    n: int
  B {.serialize(transparent).} = object
    inner: A
func toWire(x: A; w: typedesc[B]): B = B(inner: x)
var w: PackedWriter
discard encode(w, A(n: 1))
NIM
reject s23TransparentCycleThroughVia 'sersir: cyclic via conversion on Wrap' <<'NIM'
import sersir, packed
type
  Wrap {.serialize(transparent).} = object
    inner: A
  A {.serialize(via(Wrap)).} = object
    n: int
func toWire(x: A; w: typedesc[Wrap]): Wrap = Wrap(inner: x)
var w: PackedWriter
discard encode(w, Wrap(inner: A(n: 1)))
NIM
reject s23ViaCycleThroughOpt 'sersir: cyclic via conversion on A' <<'NIM'
import sersir, packed, std/opt
type
  A {.deserialize(via(Opt[B])).} = object
    n: int
  B {.deserialize(via(A)).} = object
    n: int
func fromWire(x: Opt[B]; t: typedesc[A]): A = A(n: 1)
func fromWire(x: A; t: typedesc[B]): B = B(n: x.n)
var r = reader([1'u8])
discard decode(r, A)
NIM
