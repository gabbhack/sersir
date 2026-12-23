## Register an existing model via `import sersir`. Keep the registering module
## in scope. To access private fields, register in the declaring module.
##
## ```nim
## import sersir
##
## type
##   Point = object
##     x, y: int
##   Box[T] = object
##     item: T
##
## deriveSerde(Point, Box)
## ```
##
## A family registration covers every specialization. Use `deriveSerde(Box[int])`
## instead of `deriveSerde(Box)` to register just one. Aliases of the same type
## share a registration, but the value and its `ref` can register separately.
## See [annotations](plugin/markers.html) for naming, defaults and field hooks.
import sersir/[core, borrow, layout]
import sersir/plugin/[markers, probes]
from sersir/codecs import ssForwarder
export markers except CodecSite, ssRegister, ssWriteBody, ssReadBody, ssCheckBinding, ssBindExpr, ssHasMarker
export core, borrow

# Structural concept lookup also considers client procedures. A matching
# name and a bool result must not opt an unrelated type into derivation.
type Registration = object

template writeFlag[T, R](model: typedesc[T]; token: typedesc[R]): typedesc
    {.plugin: "plugin/derivecodec".}
template readFlag[T, R](model: typedesc[T]; token: typedesc[R]): typedesc
    {.plugin: "plugin/derivecodec".}

# Concepts inspect signatures, not bodies. The plugin returns Registration only when
# the model opts into that direction. Never install a catch-all object codec.
# Pass (T,) rather than T: a tuple typedesc has no module of attached
# model operations. The plugin unwraps it without instantiating a value.
proc ssWriteFlag*[T: object](x: T): writeFlag((T, ), Registration) {.untyped.} =
  default(writeFlag((T, ), Registration))
proc ssReadFlag*[T: object](x: T): readFlag((T, ), Registration) {.untyped.} =
  default(readFlag((T, ), Registration))
proc ssWriteFlag*[T: object](x: ref T): writeFlag((ref T, ), Registration) {.untyped.} =
  default(writeFlag((ref T, ), Registration))
proc ssReadFlag*[T: object](x: ref T): readFlag((ref T, ), Registration) {.untyped.} =
  default(readFlag((ref T, ), Registration))

type
  WriteMarked = concept
    proc ssWriteFlag(x: Self): Registration
  ReadMarked = concept
    proc ssReadFlag(x: Self): Registration

proc serialize*[ssAdapter: Serializer; T: WriteMarked](ssWriter: var ssAdapter; ssObj: T)
    {.untyped, ssForwarder, raises: SerdeFailure.} =
  ## Write one value of a model marked with `serde` or `serialize`.
  ssWriteBody((T, ), "", CodecSite[T])

proc deserialize*[ssAdapter: Deserializer; T: ReadMarked](ssReader: var ssAdapter; ssType: typedesc[T]): T
    {.untyped, ssForwarder, raises: SerdeFailure.} =
  ## Read one value of a model marked with `serde` or `deserialize`.
  ssReadBody((T, ), "", CodecSite[T])

# Register named types, generic families or individual specializations.
# Preserve the name of a specialized alias for the typed ssRegister call.
template deriveSerde*(models: varargs[untyped]) {.plugin: "plugin/derivecodec".}
  ## Register both directions for one or more types without marking them.

template deriveSerialize*(models: varargs[untyped]) {.plugin: "plugin/derivecodec".}
  ## Generate writers only. Do not also register the same model for writing.

template deriveDeserialize*(models: varargs[untyped]) {.plugin: "plugin/derivecodec".}
  ## Generate readers only. Missing fields follow the same rules as for `serde`.
