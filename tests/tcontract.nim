## The minimal adapter contract does not load the generator or standard codecs.
import sersir/protocol
when SersirProtocolVersion != 4: {.error: "unexpected contract".}
when declared(serde) or declared(deriveSerde) or declared(serdeOptions) or declared(configured) or
    declared(encode) or declared(TextSpan) or declared(Result) or
    declared(FieldKey) or declared(KnownKey) or declared(PlanMatch):
  {.error: "non-protocol symbol in adapter contract".}

type Plain = object
proc writeBool(s: var Plain; x: bool) = discard
proc writeInt(s: var Plain; x: int64) = discard
proc writeUInt(s: var Plain; x: uint64) = discard
proc writeString(s: var Plain; x: string) = discard
proc writePresence(s: var Plain; x: bool) = discard
proc beginSeq(s: var Plain; n: int) = discard
proc writeElement(s: var Plain; i: ElementPosition) = discard
proc endSeq(s: var Plain) = discard
proc beginRecord(s: var Plain; n: int) = discard
proc writeField(s: var Plain; i: RecordPosition; name: string) = discard
proc endRecord(s: var Plain) = discard
proc accept[S: Serializer](s: var S) = s.writeBool(true)
var plain: Plain
accept(plain)
