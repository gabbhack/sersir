## Only the type is imported by the caller. Attached overloads must not
## steal option or table operations, including the old anchor name.
import sersir, std/[tables, hashes, opt]

type Amount* = distinct int
func `==`*(x, y: Amount): bool = int(x) == int(y)
func hash*(v: Amount): Hash = hash(int(v))
proc deserialize*[D: Deserializer](d: var D; t: typedesc[Amount]): Amount {.raises: SerdeFailure.} =
  Amount(d.readInt())

proc ssTableAnchor*(t: var Table[string, Amount]; key: string; v: Amount) = discard
proc ssTableAnchor*(t: Table[Amount, int]; key: Amount): bool = false

# Not imported by the decoder. Only the payload could attach this helper.
proc optSome*[T](inst: typedesc[T]; v: Amount): Opt[Amount] = none[Amount]()
