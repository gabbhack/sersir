# id: kindReaderMissingNamed
# mode: check
# category: nimony
# expect: does not match constraint KindReader
import sersir
type MiniNoPeek = object
func recordMode(d: MiniNoPeek): NamedLayout = NamedLayout()
proc readBool(d: var MiniNoPeek): bool = false
proc readInt(d: var MiniNoPeek): int64 = 0
proc readString(d: var MiniNoPeek): string = ""
proc readPresence(d: var MiniNoPeek): bool = false
proc openSeq(d: var MiniNoPeek): ContainerSize = UnknownCount()
proc nextElement(d: var MiniNoPeek; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq(d: var MiniNoPeek) = discard
proc openRecord(d: var MiniNoPeek) = discard
proc nextField(d: var MiniNoPeek; index: RecordPosition; count: int): NamedField = NameEnd()
proc closeRecord(d: var MiniNoPeek) = discard
proc finishRead(d: var MiniNoPeek) = discard
type Recipient = object
  case
  of ChatNumber: number: int64
  of Channel: username: string
proc deserialize*[D: KindReader](d: var D; t: typedesc[Recipient]): Recipient {.raises: SerdeFailure.} =
  case d.peekKind()
  of vkNumber: result = Recipient.ChatNumber(number: deserialize(d, int64))
  of vkString: result = Recipient.Channel(username: deserialize(d, string))
  else: reject(wrongType, "expected chat ID or username")
var d: MiniNoPeek
discard deserialize(d, Recipient)
