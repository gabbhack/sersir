## Reproducible language probes, not a throughput or copy-count benchmark.
import std/[assertions, opt]

type Buffer = object
  text: string

func init(b: out Buffer) = b = Buffer(text: "initial")
func replace(b: var Buffer; text: sink string) = b.text = text
func view(b: Buffer): lent string = b.text
func inspect(text: openArray[char]): int = text.len

var b: Buffer
init(b)
let text = "sample"
replace(b, text)
assert view(b) == text and inspect(view(b)) == 6
replace(b, "new")
assert view(b) == "new" and text == "sample"

# Nim #19979, #20031 and #20033, using Nimony signatures.
proc pair[T](t: typedesc[T]): Opt[(T, )] = none[(T, )]()
assert pair(int).isNone
func dispatch(n: uint64): bool =
  case n
  of 0'u64: true
  else: false
assert dispatch(0'u64) and not dispatch(high(uint64))
template initial[T: HasDefault](): T = default(T)
assert initial[int]() == 0

# Variant construction in a sequence (Nim #21350). A `var` argument
# addressing a discriminator (#16504) is only a compilation probe.
type Packet = object
  case active: bool
  of true: text: string
  of false: count: int
proc accept(x: var bool) = discard
var packets: seq[Packet] = @[]
packets.add Packet(active: true, text: "a")
packets.add Packet(active: false, count: 2)
accept(packets[0].active)
assert packets[0].text == "a" and packets[1].count == 2
