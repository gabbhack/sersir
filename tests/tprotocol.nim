import std/[assertions, result, opt]
import sersir
# Import only the types, not their overloads. Their codecs must still be found.
from models import User, UserId
from packed import PackedWriter, reader

proc expectError[T](r: Result[T, SerdeError]; kind: ErrorKind; path = "") =
  assert r.isErr, "expected " & $kind & " at " & path
  let e = r.error(default(SerdeError))
  assert e.kind == kind, "expected " & $kind & ", got " & $e.kind & ": " & e.message
  assert e.path == path, "expected " & path & ", got " & e.path
  assert e.message.len > 0

let ada = User(id: UserId(7), name: "Ada", active: true, scores: @[2'i8, 3'i8], alias: none[string]())
let packedBytes = @[7'u8, 3, 65, 100, 97, 1, 2, 2, 3, 0]

proc checkAda(r: Result[User, SerdeError]) =
  assert r.isOk, r.error(default(SerdeError)).message
  let u = r.get(default(User))
  assert int(u.id) == 7 and u.name == "Ada" and u.active
  assert u.scores == ada.scores and u.alias.isNone

var w = default(PackedWriter)
let bytes = encode(w, ada)
assert bytes.get(@[]) == packedBytes
var r = reader(packedBytes)
checkAda(decode(r, User))

# The same logical failure must not depend on the input representation.
var overflow = reader(@[1'u8, 7, 3, 65, 100, 97, 1, 2, 1, 128, 0])
expectError(decode(overflow, seq[User]), outOfRange, "/0/scores/1")
var truncated = reader(@[7'u8, 3, 65])
expectError(decode(truncated, User), invalidSyntax, "/name")
var extra = reader(@[1'u8, 0])
expectError(decode(extra, bool), trailingData)
var badWriter = default(PackedWriter)
expectError(encode(badWriter, @[3, 256]), outOfRange, "/1")

type Internal = object
  secret: int
assert not compiles(encode(w, Internal(secret: 1)))
