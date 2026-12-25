# id: proto4AccelWithoutNextField
# mode: check
# category: schema
# expect: sersir: deserializer must declare one recordMode
import sersir
type AccelOnly = object
func recordMode(d: AccelOnly): NamedLayout = NamedLayout()
proc readBool(d: var AccelOnly): bool = false
proc readInt(d: var AccelOnly): int64 = 0
proc readString(d: var AccelOnly): string = ""
proc readPresence(d: var AccelOnly): bool = false
proc openSeq(d: var AccelOnly): ContainerSize = UnknownCount()
proc nextElement(d: var AccelOnly; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq(d: var AccelOnly) = discard
proc openRecord(d: var AccelOnly) = discard
proc nextMatchedField(d: var AccelOnly; index: RecordPosition; names: openArray[string]; expected: SpellingHint;
    plan: openArray[KeyPlanEntry]; canSkip: bool): MatchedField = MatchEnd()
proc closeRecord(d: var AccelOnly) = discard
proc finishRead(d: var AccelOnly) = discard
type Row {.serde.} = object
  a: int
var d: AccelOnly
discard decode(d, Row)
