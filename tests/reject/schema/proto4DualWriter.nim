# id: proto4DualWriter
# mode: check
# category: schema
# expect: sersir: serializer declares both NamedLayout and PositionalLayout recordMode
import sersir
type DualWriter = object
func recordMode(s: DualWriter): NamedLayout = NamedLayout()
func recordMode(s: DualWriter): PositionalLayout = PositionalLayout()
proc writeBool(s: var DualWriter; x: bool) = discard
proc writeInt(s: var DualWriter; x: int64) = discard
proc writeString(s: var DualWriter; x: string) = discard
proc writePresence(s: var DualWriter; present: bool) = discard
proc beginSeq(s: var DualWriter; count: int) = discard
proc writeElement(s: var DualWriter; index: ElementPosition) = discard
proc endSeq(s: var DualWriter) = discard
proc beginRecord(s: var DualWriter; count: int) = discard
proc writeField(s: var DualWriter; index: RecordPosition; name: string) = discard
proc endRecord(s: var DualWriter) = discard
proc finishWrite(s: var DualWriter): int = 0
type Row {.serde.} = object
  a: int
var w: DualWriter
discard encode(w, Row(a: 1))
