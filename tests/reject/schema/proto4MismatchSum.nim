# id: proto4MismatchSum
# mode: check
# category: schema
# expect: sersir: deserializer must declare one recordMode
# allow: BadSumReader does not match constraint NamedDeserializer
import sersir
type BadSumReader = object
func recordMode(d: BadSumReader): NamedLayout = NamedLayout()
proc readBool(d: var BadSumReader): bool = false
proc readInt(d: var BadSumReader): int64 = 0
proc readString(d: var BadSumReader): string = ""
proc readPresence(d: var BadSumReader): bool = false
proc openSeq(d: var BadSumReader): ContainerSize = UnknownCount()
proc nextElement(d: var BadSumReader; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq(d: var BadSumReader) = discard
proc openRecord(d: var BadSumReader) = discard
proc nextField(d: var BadSumReader; index: RecordPosition; count: int): PositionalField = IndexEnd()
proc closeRecord(d: var BadSumReader) = discard
proc finishRead(d: var BadSumReader) = discard
type Sum {.serde.} = object
  case
  of A: x: int
  of B: discard
var d: BadSumReader
discard deserialize(d, Sum)
