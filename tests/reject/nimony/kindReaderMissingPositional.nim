# id: kindReaderMissingPositional
# mode: check
# category: nimony
# expect: Recipient does not match constraint T
import sersir, packed
type Recipient = object
  case
  of ChatNumber: number: int64
  of Channel: username: string
proc deserialize*[D: KindReader](d: var D; t: typedesc[Recipient]): Recipient {.raises: SerdeFailure.} =
  case d.peekKind()
  of vkNumber: result = Recipient.ChatNumber(number: deserialize(d, int64))
  of vkString: result = Recipient.Channel(username: deserialize(d, string))
  else: reject(wrongType, "expected chat ID or username")
var d = reader([])
discard decode(d, Recipient)
