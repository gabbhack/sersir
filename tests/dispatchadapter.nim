## The client imports only the types and constructors. None of the decoys
## are in its lexical scope. Nimony can still attach them to their arguments.
import std/tables
include packed
include named

proc writeSequence*(w: var PackedWriter; x: openArray[int]) = panic "writeSequence"
proc readSequence*(r: var PackedReader; t: typedesc[int]): seq[int] = panic "readSequence"
proc readSequence*[T](r: var PackedReader; t: typedesc[T]): seq[T] = panic "generic readSequence"
proc writeItems*[A, B](w: var PackedWriter; x: openArray[int]) = panic "writeItems"
proc requireItem*(r: var PackedReader; i, n: int) = panic "requireItem"
proc finishFixed*(r: var PackedReader; i, n: int) = panic "finishFixed"
proc readNamed*(r: var Named; t: typedesc[int]): Table[string, int] = panic "readNamed"
proc writeNamed*(w: var KeyWriter; x: Table[string, int]) = panic "writeNamed"

proc writeSchemaField*(w: var KeyWriter; index: int; key: string) = panic "writeSchemaField"
proc openVariant*(w: var PackedWriter; name: string; i: int) = panic "openVariant"
proc closeVariant*(w: var PackedWriter) = panic "closeVariant"
proc readVariant*(r: var PackedReader; names: openArray[string]): int = 1
proc finishVariant*(r: var PackedReader; name: string) = panic "finishVariant"
proc requireNamedWriter*(w: var PackedWriter) = discard
proc requireNamedReader*(r: var PackedReader) = discard
proc checkWriteMode*(t: typedesc[PackedWriter]) = discard
proc checkReadMode*(t: typedesc[PackedReader]) = discard
proc ignoreValue*(r: var Named) = panic "ignoreValue"
