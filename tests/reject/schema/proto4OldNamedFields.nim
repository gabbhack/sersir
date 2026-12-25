# id: proto4OldNamedFields
# mode: check
# category: schema
# expect: sersir: serializer must declare recordMode returning NamedLayout or PositionalLayout
import sersir
type OldWriter = object
template namedFields(s: OldWriter): bool = false
proc writeBool(s: var OldWriter; x: bool) = discard
proc writeInt(s: var OldWriter; x: int64) = discard
proc writeString(s: var OldWriter; x: string) = discard
proc writePresence(s: var OldWriter; present: bool) = discard
proc beginSeq(s: var OldWriter; count: int) = discard
proc writeElement(s: var OldWriter; index: ElementPosition) = discard
proc endSeq(s: var OldWriter) = discard
proc beginRecord(s: var OldWriter; count: int) = discard
proc writeField(s: var OldWriter; index: RecordPosition; name: string) = discard
proc endRecord(s: var OldWriter) = discard
proc finishWrite(s: var OldWriter): int = 0
type Row {.serde.} = object
  a: int
var w: OldWriter
discard encode(w, Row(a: 1))
