## Ordinary element and collection codecs are open. All other routines below
## belong to their arguments but must not take over Sersir's bookkeeping.
import checkcalls
import sersir, sersir/[maps, series], packed, named
import std/[assertions, opt, tables]

type
  Amount = distinct int
  Invoice {.serde.} = object
    due: Amount
  State = object
    sum: int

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
proc ssReadBody*[T](t: typedesc[Invoice]; site: string; ctx: typedesc[T]) = panic "ssReadBody"

var xs: seq[Amount] = @[]
xs.add Amount(42)
assert int(xs[0]) == 99
assert system(3) == 4 and tables(3) == 5
var raw = reader([41'u8])
assert int(must(decode(raw, Amount))) == 42
var invoice = reader([41'u8])
assert int(must(decode(invoice, Invoice)).due) == 42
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
