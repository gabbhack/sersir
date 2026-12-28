# id: pairWriteOnlyLocalReadConflict
# mode: check
# category: schema
# expect: sersir: duplicate read name: b
import sersir
type WriteOnly = object
func recordMode*(w: WriteOnly): NamedLayout = NamedLayout()
proc writeBool*(w: var WriteOnly; v: bool) = discard
proc writeInt*(w: var WriteOnly; v: int64) = discard
proc writeString*(w: var WriteOnly; v: string) = discard
proc writePresence*(w: var WriteOnly; present: bool) = discard
proc beginSeq*(w: var WriteOnly; count: int) = discard
proc writeElement*(w: var WriteOnly; index: ElementPosition) = discard
proc endSeq*(w: var WriteOnly) = discard
proc beginRecord*(w: var WriteOnly; count: int) = discard
proc writeField*(w: var WriteOnly; index: RecordPosition; name: string) = discard
proc endRecord*(w: var WriteOnly) = discard
proc finishWrite*(w: var WriteOnly): int = 0
type Bad {.serde.} = object
  a {.aliases("b").}: int
  b: int
var w: WriteOnly
discard encode(w, Bad(a: 1, b: 2))
