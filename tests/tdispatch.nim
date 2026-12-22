import sersir, sersir/maps, std/[assertions, result, tables]
from dispatchadapter import PackedWriter, PackedReader, reader, Named, KeyWriter, script
from operationmodel import failure

when declared(writeSequence) or declared(requireNamed):
  {.error: "the adapter decoys must not be imported".}

var writer: PackedWriter
assert encode(writer, @[42]).get(@[]) == @[1'u8, 42]
var seqInput = reader([1'u8, 42])
assert decode(seqInput, seq[int]).get(@[]) == @[42]
var complete = reader([1'u8, 43])
assert decode(complete, array[1, int]).get([0])[0] == 43
var short = reader([1'u8, 42])
failure(decode(short, (int, int)), invalidValue, "/1")
var long = reader([2'u8, 42, 43])
failure(decode(long, array[1, int]), invalidValue, "/1")

var mapInput = script(@["key"], @[42])
let tab = decode(mapInput, Table[string, int]).get(initTable[string, int]())
assert tab.getOrDefault("key", 0) == 42
var keys: KeyWriter
assert encode(keys, tab).get(@[]) == @["key"]

type
  Marked {.serde.} = object
    case
    of First: discard
    of Second: discard
  Registered = object
    case
    of Start: discard
    of Stop: discard
  NamedOnly {.serde.} = object
    a {.skipDeserializing, defaultValue: 7.}: int
    b: int

deriveSerde(Registered)
var marked, registered: PackedWriter
assert encode(marked, Marked.First()).get(@[]) == @[0'u8]
assert encode(registered, Registered.Start()).get(@[]) == @[0'u8]
var m = reader([0'u8])
case decode(m, Marked).get(Marked.Second())
of First(): discard
of Second(): panic "changed marked variant"
var r = reader([0'u8])
case decode(r, Registered).get(Registered.Stop())
of Start(): discard
of Stop(): panic "changed explicit variant"
var w: PackedWriter
failure(encode(w, NamedOnly(b: 42)), unsupportedValue, "")
var d = reader([42'u8])
failure(decode(d, NamedOnly), unsupportedValue, "")
var namedInput = script(@["extra", "b"], @[9, 42])
let row = decode(namedInput, NamedOnly).get(NamedOnly())
assert row.a == 7 and row.b == 42 and namedInput.skipped == 1
