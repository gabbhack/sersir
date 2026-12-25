# id: proto4MissingReadMode
# mode: check
# category: schema
# expect: sersir: deserializer must declare one recordMode
import sersir
type NoMode = object
proc readBool(d: var NoMode): bool = false
proc readInt(d: var NoMode): int64 = 0
proc readString(d: var NoMode): string = ""
proc readPresence(d: var NoMode): bool = false
proc openSeq(d: var NoMode): ContainerSize = UnknownCount()
proc nextElement(d: var NoMode; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq(d: var NoMode) = discard
proc openRecord(d: var NoMode) = discard
proc nextField(d: var NoMode; index: RecordPosition; count: int): NamedField = NameEnd()
proc closeRecord(d: var NoMode) = discard
proc finishRead(d: var NoMode) = discard
type Row {.serde.} = object
  a: int
var d: NoMode
discard decode(d, Row)
