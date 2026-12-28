# id: s04ClientAliasOverride
# mode: check
# category: nimony
# expect: ref ModelIncluded not nil does not match constraint T
import sersir, packed
import s04bridge
type
  FakeAlias {.serde(skipPrivate).} = ref ModelIncluded
var w: PackedWriter
discard encode(w, FakeAlias())
