import checkcalls
import sersir, sersir/maps, std/[assertions, tables]
from dispatchadapter import PackedWriter, PackedReader, reader, Named, KeyWriter, script
from operationmodel import failure

when declared(writeSequence) or declared(requireNamed) or declared(writeSchemaField):
  {.error: "the adapter decoys must not be imported".}

var writer: PackedWriter
assert must(encode(writer, @[42])) == @[1'u8, 42]
var seqInput = reader([1'u8, 42])
assert must(decode(seqInput, seq[int])) == @[42]
var complete = reader([1'u8, 43])
assert must(decode(complete, array[1, int]))[0] == 43
var short = reader([1'u8, 42])
failure(rejected(decode(short, (int, int))), invalidValue, "/1")
var long = reader([2'u8, 42, 43])
failure(rejected(decode(long, array[1, int])), invalidValue, "/1")

var mapInput = script(@["key"], @[42])
let tab = must(decode(mapInput, Table[string, int]))
assert tab.getOrDefault("key", 0) == 42
var keys: KeyWriter
assert must(encode(keys, tab)) == @["key"]

type
  Marked {.serde.} = object
    case
    of First: discard
    of Second: discard
  Registered = object
    case
    of Start: discard
    of Stop: discard
  Internal {.serde(tag("type")).} = object
    case
    of Empty: discard
    of Full: id: int
  Adjacent {.serde(tag("kind"), content("data")).} = object
    case
    of Item: id: int
    of Done: discard
  NamedOnlyOut {.serialize.} = object
    a {.skipSerializeIf(isZero).}: int
    b: int
  NamedOnlyIn {.deserialize.} = object
    a {.skipDeserializing, defaultValue: 7.}: int
    b: int

func isZero(x: int): bool = x == 0

deriveSerde(Registered)
var constructorKeys, tagKeys, contentKeys: KeyWriter
assert must(encode(constructorKeys, Marked.First())) == @["First"]
assert must(encode(tagKeys, Internal.Full(id: 1))) == @["type", "id"]
assert must(encode(contentKeys, Adjacent.Item(id: 2))) == @["kind", "data", "id"]

var marked, registered: PackedWriter
assert must(encode(marked, Marked.First())) == @[0'u8]
assert must(encode(registered, Registered.Start())) == @[0'u8]
var m = reader([0'u8])
case must(decode(m, Marked))
of First(): discard
of Second(): panic "changed marked variant"
var r = reader([0'u8])
case must(decode(r, Registered))
of Start(): discard
of Stop(): panic "changed explicit variant"
var w: PackedWriter
failure(rejected(encode(w, NamedOnlyOut(b: 42))), unsupportedValue, "")
var d = reader([42'u8])
failure(rejected(decode(d, NamedOnlyIn)), unsupportedValue, "")
var namedInput = script(@["extra", "b"], @[9, 42])
let row = must(decode(namedInput, NamedOnlyIn))
assert row.a == 7 and row.b == 42 and namedInput.skipped == 1
