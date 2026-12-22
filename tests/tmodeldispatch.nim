## Ordinary element and collection codecs are open. All other routines below
## belong to their arguments but must not take over Sersir's bookkeeping.
import sersir, sersir/[maps, series], packed, named
import std/[assertions, opt, result, tables]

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
proc some*(x: Amount): Opt[Amount] = panic "some"
proc ok*[T, E](x: Amount): Result[Amount, SerdeError] = panic "ok"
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
assert int(decode(raw, Amount).get(Amount(0))) == 42
var invoice = reader([41'u8])
assert int(decode(invoice, Invoice).get(Invoice()).due) == 42
var present = reader([1'u8, 41])
assert int(decode(present, Opt[Amount]).get(none[Amount]()).get(Amount(0))) == 42
var tableInput = script(@["key"], @[41])
let tab = decode(tableInput, Table[string, Amount]).get(initTable[string, Amount]())
assert int(tab.getOrDefault("key")) == 42
var input = reader([1'u8, 41])
let values = decode(input, seq[Amount]).get(@[])
assert int(values[0]) == 42
var output: PackedWriter
assert encode(output, values).get(@[]) == @[1'u8, 43]

# A codec for the whole collection still wins over generic traversal.
type Token = distinct int
proc deserialize*[D: Deserializer](d: var D; t: typedesc[Token]): Token {.raises: SerdeFailure.} = Token(d.readInt())
proc serialize*[S: Serializer](s: var S; x: Token) {.raises: SerdeFailure.} = s.writeInt(int64(x))
proc deserialize*[D: Deserializer](d: var D; t: typedesc[seq[Token]]): seq[Token] {.raises: SerdeFailure.} =
  @[Token(d.readInt() + 6)]
proc serialize*[S: Serializer](s: var S; xs: seq[Token]) {.raises: SerdeFailure.} = s.writeInt(int64(xs[0]) + 2)
var tokenInput = reader([41'u8])
let tokens = decode(tokenInput, seq[Token]).get(@[])
assert int(tokens[0]) == 47
var tokenOutput: PackedWriter
assert encode(tokenOutput, tokens).get(@[]) == @[49'u8]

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
