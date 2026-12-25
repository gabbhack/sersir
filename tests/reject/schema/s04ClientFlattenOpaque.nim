# id: s04ClientFlattenOpaque
# mode: check
# category: schema
# expect: sersir: cannot flatten OpaquePrivate at Wrap.inner; mark OpaquePrivate with flattenable
import sersir, packed
import s04bridge
type Wrap {.serde.} = object
  inner {.flatten.}: OpaquePrivate
var w: PackedWriter
discard encode(w, Wrap(inner: makeOpaque(1, 2)))
