# id: pairReadOnlyLocalWriteConflict
# mode: check
# category: schema
# expect: sersir: skipSerializeIf is not allowed in paired schema Bad.a
import sersir
type ReadOnly = object
func recordMode*(r: ReadOnly): NamedLayout = NamedLayout()
proc readBool*(r: var ReadOnly): bool = false
proc readInt*(r: var ReadOnly): int64 = 0
proc readString*(r: var ReadOnly): string = ""
proc readPresence*(r: var ReadOnly): bool = false
proc openSeq*(r: var ReadOnly): ContainerSize = ExactCount(length: 0)
proc nextElement*(r: var ReadOnly; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq*(r: var ReadOnly) = discard
proc openRecord*(r: var ReadOnly) = discard
proc nextField*(r: var ReadOnly; index: RecordPosition; count: int): NamedField = NameEnd()
proc closeRecord*(r: var ReadOnly) = discard
proc finishRead*(r: var ReadOnly) = discard
func isZero(x: int): bool = x == 0
type Bad {.serde.} = object
  a {.skipSerializeIf(isZero).}: int
var r: ReadOnly
discard decode(r, Bad)
