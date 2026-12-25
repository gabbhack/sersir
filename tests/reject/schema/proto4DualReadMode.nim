# id: proto4DualReadMode
# mode: check
# category: schema
# expect: sersir: deserializer declares both NamedLayout and PositionalLayout recordMode
import sersir
type DualReader = object
func recordMode(d: DualReader): NamedLayout = NamedLayout()
func recordMode(d: DualReader): PositionalLayout = PositionalLayout()
proc readBool(d: var DualReader): bool = false
proc readInt(d: var DualReader): int64 = 0
proc readString(d: var DualReader): string = ""
proc readPresence(d: var DualReader): bool = false
proc openSeq(d: var DualReader): ContainerSize = UnknownCount()
proc nextElement(d: var DualReader; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq(d: var DualReader) = discard
proc openRecord(d: var DualReader) = discard
proc nextField(d: var DualReader; index: RecordPosition; count: int): NamedField = NameEnd()
proc nextField(d: var DualReader; index: RecordPosition; count: int): PositionalField = IndexEnd()
proc closeRecord(d: var DualReader) = discard
proc finishRead(d: var DualReader) = discard
type Row {.serde.} = object
  a: int
var d: DualReader
discard decode(d, Row)
