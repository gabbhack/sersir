# id: s04ClientAliasOverride
# mode: check
# category: nimony
# expect: Type mismatch
import sersir, packed
import s04bridge
type
  FakeAlias {.serde(skipPrivate).} = ref ModelIncluded
var w: PackedWriter
discard encode(w, FakeAlias())
