## Ordinary element and collection codecs are open. All other routines below
## belong to their arguments but must not take over Sersir's bookkeeping.
import checkcalls
import sersir, sersir/[maps, series], packed, named
import std/[assertions, opt, tables]

type
  Amount = distinct int
  Invoice {.serde.} = object
    due: Amount
  Entry = object
    id: int
  State = object
    sum: int

deriveSerde(Entry)

proc serialize*[S: Serializer](s: var S; x: Amount) {.raises: SerdeFailure.} = s.writeInt(int64(x) + 1)
proc deserialize*[D: Deserializer](d: var D; t: typedesc[Amount]): Amount {.raises: SerdeFailure.} =
  Amount(d.readInt() + 1)

proc system*(n: int): int = n + 1
proc tables*(n: int): int = n + 2
proc add*(xs: var seq[Amount]; x: Amount) = xs = @[Amount(99)]
proc add*[T](xs: var seq[Amount]; x: Amount) = panic "generic add"
proc add*[T](xs: var seq[T]; v: string) = panic "unrelated add"
proc toOpenArray*(xs: seq[Amount]): openArray[Amount] = panic "toOpenArray"
proc seqView*(xs: seq[Amount]): openArray[Amount] = panic "seqView"
proc seqLen*(xs: seq[Amount]): int = panic "seqLen"
proc appendItem*[T](xs: var seq[Amount]; v: Amount) = panic "appendItem"
proc emptySeq*[T](): seq[T] = panic "emptySeq"
proc some*[T](v: Amount): Opt[T] = none[T]()
proc contains*[K, V](t: Table[string, Amount]; key: string): bool = false
proc mgetOrPut*[K, V](t: var Table[string, Amount]; k: string; v: Amount): var Amount = panic "generic mget"
proc contains*(t: Table[string, Amount]; key: string): bool = false
proc hasKeyOrPut*(t: var Table[string, Amount]; key: string; v: Amount): bool = true
proc `[]=`*[K, V](t: var Table[string, Amount]; k: string; v: Amount) = panic "generic table store"
proc some*(x: Amount): Opt[Amount] = panic "some"
proc `[]=`*(t: var Table[string, Amount]; k: string; v: Amount) = panic "table store"
proc emptySlot*(t: typedesc[Amount]): int = panic "emptySlot"
proc filled*[T](x: Amount): int = panic "filled"
proc readFlag*[T](t: typedesc[Invoice]; token: typedesc[T]): int = 0

# Both registration paths must reach the plugin even when the model offers
# the old direct-operand signatures and the matching structural signatures.
template ssWriteBody*(m, site, ctx, w: typed; x: Invoice; t: typed) = discard
template ssReadBody*(m, site, ctx, d: typed; x: Invoice; t: typed) = x = Invoice(due: Amount(99))
template ssWriteBody*(m, site, ctx, w: typed; x: Entry; t: typed) = discard
template ssReadBody*(m, site, ctx, d: typed; x: Entry; t: typed) = x = Entry(id: 99)
template ssWriteBody*(m, site, ctx: typed; args: (PackedWriter, Invoice); t: typed) = panic "write Invoice"
template ssReadBody*(m, site, ctx: typed; args: (PackedReader, Invoice); t: typed) = panic "read Invoice"
template ssWriteBody*(m, site, ctx: typed; args: (PackedWriter, Entry); t: typed) = panic "write Entry"
template ssReadBody*(m, site, ctx: typed; args: (PackedReader, Entry); t: typed) = panic "read Entry"

var xs: seq[Amount] = @[]
xs.add Amount(42)
assert int(xs[0]) == 99
assert system(3) == 4 and tables(3) == 5
var raw = reader([41'u8])
assert int(must(decode(raw, Amount))) == 42
var invoiceWriter: PackedWriter
assert must(encode(invoiceWriter, Invoice(due: Amount(41)))) == @[42'u8]
var invoice = reader([41'u8])
assert int(must(decode(invoice, Invoice)).due) == 42
var entryWriter: PackedWriter
let wire = must(encode(entryWriter, Entry(id: 42)))
assert wire == @[42'u8]
var entryReader = reader(wire)
assert must(decode(entryReader, Entry)).id == 42
var truncated = reader(@[])
let missing = rejected(decode(truncated, Entry))
assert missing.kind == invalidSyntax and missing.path == "/id"
var present = reader([1'u8, 41])
assert int(must(decode(present, Opt[Amount])).get(Amount(0))) == 42
# A procedure value with the wrong parameter mode can lose the owned payload.
var owned = reader([1'u8, 2, 41, 12])
let payload = must(decode(owned, Opt[seq[Amount]])).get(@[])
assert payload.len == 2 and int(payload[0]) == 42 and int(payload[1]) == 13
var tableInput = script(@["key", "other"], @[41, 12])
let tab = must(decode(tableInput, Table[string, Amount]))
assert int(tab.getOrDefault("key")) == 42 and int(tab.getOrDefault("other")) == 13
var repeated = script(@["key", "key"], @[41])
let duplicate = rejected(decode(repeated, Table[string, Amount]))
assert duplicate.kind == duplicateField and duplicate.path == "/key"
var input = reader([1'u8, 41])
let values = must(decode(input, seq[Amount]))
assert int(values[0]) == 42
var output: PackedWriter
assert must(encode(output, values)) == @[1'u8, 43]

# A codec for the whole collection still wins over generic traversal.
type Token = distinct int
proc deserialize*[D: Deserializer](d: var D; t: typedesc[Token]): Token {.raises: SerdeFailure.} = Token(d.readInt())
proc serialize*[S: Serializer](s: var S; x: Token) {.raises: SerdeFailure.} = s.writeInt(int64(x))
proc deserialize*[D: Deserializer](d: var D; t: typedesc[seq[Token]]): seq[Token] {.raises: SerdeFailure.} =
  @[Token(d.readInt() + 6)]
proc serialize*[S: Serializer](s: var S; xs: seq[Token]) {.raises: SerdeFailure.} = s.writeInt(int64(xs[0]) + 2)
var tokenInput = reader([41'u8])
let tokens = must(decode(tokenInput, seq[Token]))
assert int(tokens[0]) == 47
var tokenOutput: PackedWriter
assert must(encode(tokenOutput, tokens)) == @[49'u8]

# A callback is already selected; an attached procedure is not a candidate.
proc consume*(s: var State; x: sink int) {.raises: SerdeFailure.} = panic "consume"
proc produce*(s: var State): int {.raises: SerdeFailure.} = panic "produce"
proc accumulate(s: var State; x: sink int) {.raises: SerdeFailure.} = s.sum += x
proc current(s: var State): int {.raises: SerdeFailure.} = s.sum
var state: State
var stream = reader([2'u8, 20, 22])
var seriesOutput: PackedWriter
try:
  assert readSeries(stream, int, state, accumulate) == 2
  writeSeries(seriesOutput, 1, state, current)
  assert seriesOutput.finishWrite() == @[1'u8, 42]
except SerdeFailure as problem: panic problem.msg
