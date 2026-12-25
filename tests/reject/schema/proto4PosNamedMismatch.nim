# id: proto4PosNamedMismatch
# mode: check
# category: schema
# expect: sersir: deserializer must declare one recordMode
import sersir
type Mismatch = object
func recordMode(d: Mismatch): PositionalLayout = PositionalLayout()
proc readBool(d: var Mismatch): bool = false
proc readInt(d: var Mismatch): int64 = 0
proc readString(d: var Mismatch): string = ""
proc readPresence(d: var Mismatch): bool = false
proc openSeq(d: var Mismatch): ContainerSize = UnknownCount()
proc nextElement(d: var Mismatch; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq(d: var Mismatch) = discard
proc openRecord(d: var Mismatch) = discard
proc nextField(d: var Mismatch; index: RecordPosition; count: int): NamedField = NameEnd()
proc closeRecord(d: var Mismatch) = discard
proc finishRead(d: var Mismatch) = discard
type Row {.serde.} = object
  a: int
var d: Mismatch
discard decode(d, Row)
