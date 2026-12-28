import checkcalls
import sersir, named, std/assertions
from settings import localSettings
from shadow import Entry, Other, OtherOut, check, local, serialize, deserialize

localSettings()
local()
var empty = script(@[], @[])
check(must(decode(empty, Entry)), must(decode(empty, Other)))
var keys: KeyWriter
assert must(encode(keys, OtherOut(visible: 1))) == @["visible"]

from mixedowner import Mixed, Registered, calls, deserialize
from std/opt import get

type Id = distinct int
func len*(v: Id): int = 98
func len*[T](v: Id): int = 99
func `+`*(x: Id; y: int): int = 97
func makePlain*[T](): int = 98
func makeOperator*[T](): int = 97

try:
  let m = decode(empty, Mixed[Id])
  assert m.plain == 42 and m.grouped == 42 and m.applied == 42
  assert m.operator == 43 and m.qualified == 42 and m.value == 6
except SerdeFailure as failure: panic diagnostic(failure).message

var present = script(@["lazy"], @[12])
let supplied = must(decode(present, Registered[Id]))
assert supplied.lazy == 12 and calls == 0
try:
  let m = decode(empty, Registered[Id])
  assert m.value == 42 and m.positional == 78 and m.named == 78
  assert m.nested.get(0) == 3 and m.selected.get(0) == 7
  assert m.lazy == 43 and calls == 1
except SerdeFailure as failure: panic diagnostic(failure).message

# No operator is imported into the decoder's module.
from opvalues import Operators, RegisteredOps, deserialize
try:
  let m = decode(empty, Operators)
  assert m.infix == 78 and m.quoted == 78 and m.prefix == 49
except SerdeFailure as failure: panic diagnostic(failure).message
try:
  let m = decode(empty, RegisteredOps)
  assert m.product == 78 and m.maximum == 78
except SerdeFailure as failure: panic diagnostic(failure).message
