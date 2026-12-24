import sersir, sersir/maps, sersir_msgpack
import std/[tables, hashes, assertions, syncio]

type Key = object
  id: int
var copies, dups: int
proc `=copy`(dest: var Key; src: Key) {.sideEffect.} =
  inc copies
  dest.id = src.id
proc `=dup`(src: Key): Key {.sideEffect.} =
  inc dups
  result = Key(id: src.id)
proc `=destroy`(x: Key) = discard
func `=wasMoved`(x: var Key) {.nodestroy, inline.} = x.id = 0
func `==`(a, b: Key): bool = a.id == b.id
func hash(a: Key): Hash = hash(a.id)
proc deserialize*[D: Deserializer](d: var D; t: typedesc[Key]): Key {.raises: SerdeFailure.} =
  result = Key(id: int(d.readInt()))
try:
  let x = fromMsgPack([0x83'u8, 1, 21, 2, 22, 3, 23], Table[Key, int])
  assert x.len == 3
  echo "key read copies=", copies, " dups=", dups
except SerdeFailure as failure: panic diagnostic(failure).message
{.feature: "assumeSync".}
