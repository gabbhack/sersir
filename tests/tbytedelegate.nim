## The public codec is open, but explicit delegation to Sersir must not
## redispatch through the same custom codec a second time.
import checkcalls, std/assertions
include packed

var writes {.threadvar.}: int
var reads {.threadvar.}: int
proc serialize*(w: var PackedWriter; x: seq[byte]) {.raises: SerdeFailure.} =
  inc writes
  if writes > 1: reject(invalidValue, "recursive byte write")
  serialize[PackedWriter, byte](w, x)

proc deserialize*(d: var PackedReader; t: typedesc[seq[byte]]): seq[byte] {.raises: SerdeFailure.} =
  inc reads
  if reads > 1: reject(invalidValue, "recursive byte read")
  result = deserialize[PackedReader, byte](d, seq[byte])

let bytes = @[42'u8]
var w: PackedWriter
try: serialize(w, bytes)
except SerdeFailure as failure: panic diagnostic(failure).message
let wire = w.finishWrite()
assert writes == 1 and wire == @[1'u8, 42]
var d = reader(wire)
assert must(deserialize(d, seq[byte])) == bytes and reads == 1
