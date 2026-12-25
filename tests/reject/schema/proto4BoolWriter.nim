# id: proto4BoolWriter
# mode: check
# category: schema
# expect: sersir: serializer must declare recordMode returning NamedLayout or PositionalLayout
import sersir
type BadWriter = object
func recordMode(s: BadWriter): bool = false
proc writeBool(s: var BadWriter; x: bool) = discard
proc writeInt(s: var BadWriter; x: int64) = discard
proc writeString(s: var BadWriter; x: string) = discard
proc writePresence(s: var BadWriter; present: bool) = discard
proc beginSeq(s: var BadWriter; count: int) = discard
proc writeElement(s: var BadWriter; index: ElementPosition) = discard
proc endSeq(s: var BadWriter) = discard
proc beginRecord(s: var BadWriter; count: int) = discard
proc writeField(s: var BadWriter; index: RecordPosition; name: string) = discard
proc endRecord(s: var BadWriter) = discard
proc finishWrite(s: var BadWriter): int = 0
type Row {.serde.} = object
  a: int
var w: BadWriter
discard encode(w, Row(a: 1))
