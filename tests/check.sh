#!/bin/sh
# Run from any directory. Point NIMONY at a specific compiler if needed.
set -eu
cd "$(dirname "$0")/.."
compiler=${NIMONY:-nimony}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
run() { "$compiler" --silentMake --path:"$PWD/src" --nimcache:"$tmp/cache" "$@"; }
for test in tests/tprotocol.nim tests/tnimony.nim tests/tderive.nim tests/tmodels.nim tests/tborrow.nim tests/tnamed.nim tests/tstandard.nim tests/tmaps.nim tests/tconformance.nim; do
  echo "$test"
  run check "$test"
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
catchFault sersirWrongCount 'reader/sample: invalidValue'
catchFault ignoreTail 'reader/trailing: expected trailingData, got success'
catchFault dropPath "reader/overflow: expected path '/0/1', got ''"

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
reject twoReaders 'serde: aliases conflicts' <<'NIM'
import sersir/derive
serde:
  type User = object
    name {.aliases("old"), renamed("new").}: string
NIM
reject twoHooks 'serde: deserWith conflicts' <<'NIM'
import sersir/derive
serde:
  type User = object
    name {.deserWith(Full), deserializeWith(Partial).}: string
NIM
reject collision 'serde: duplicate read name' <<'NIM'
import sersir/derive
serde:
  type User = object
    name {.aliases("nick").}: string
    nick: string
NIM
reject writeCollision 'serde: duplicate write name' <<'NIM'
import sersir/derive
serde:
  type User = object
    name {.renameSerialize("nick").}: string
    nick: string
NIM
reject noKeys 'serde: untagged branch needs a stable visible key' <<'NIM'
import sersir/derive
serde:
  type Invisible = object
    case kind {.untagged.}: bool
    of true: hidden {.skipSerializeIf(isZero).}: int
    else: discard
NIM
reject aliasModel 'serde: declare aliases in a client module' <<'NIM'
import sersir/derive
serde:
  type
    Outcome[T] = object
      case
      of Success: value: T
      of Failure: discard
    Reply = Outcome[int]
NIM
reject hiddenTag 'serde: cannot skip a discriminator' <<'NIM'
import sersir/derive
serde:
  type Item = object
    case kind {.skipped.}: bool
    of true: i: int
    else: discard
NIM
reject emptyChoices 'serde: untagged has multiple empty branches' <<'NIM'
import sersir/derive
serde:
  type Item = object
    case kind {.untagged.}: bool
    of true: discard
    else: discard
NIM
reject ambiguousChoice 'serde: untagged needs one selector per branch' <<'NIM'
import sersir/derive
serde:
  type
    K = enum a, b, c
    Item = object
      case kind {.untagged.}: K
      of a, b: i: int
      else: discard
NIM
reject duplicateTag 'serde: duplicate constructor name' <<'NIM'
import sersir/derive
serde:
  type Item {.renameAll(SnakeCase).} = object
    case
    of VisitNow: i: int
    of Visit_Now: j: int
NIM
reject baseCollision 'serde: duplicate read name' <<'NIM'
import sersir/derive
serde:
  type
    Base[T] = object of RootObj
      id {.aliases("old").}: T
    Child = object of Base[int]
      old: string
NIM
reject undeclaredBase 'serde: declare base Parent in the same serde block' <<'NIM'
import sersir/derive
type Parent = object of RootObj
  id: int
serde:
  type Child = object of Parent
    x: int
NIM
reject privateSelector 'serde: cannot skip a discriminator' <<'NIM'
import sersir/derive
serde:
  type Private {.skipPrivate.} = object
    case kind: bool
    of true: x*: int
    else: discard
NIM
