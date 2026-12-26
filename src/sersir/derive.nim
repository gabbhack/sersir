## Opt a nominal model into automatic serialization via a single grouped owner
## marker on its declaration: `{.serde(...).}`, `{.serialize(...).}`, or
## `{.deserialize(...).}`.
##
## ```nim
## import sersir
##
## type
##   Point* {.serde.} = object
##     x*, y*: int
##   Box*[T] {.serde(renameAll(SnakeCase)).} = object
##     itemValue*: T
## ```
##
## A marker on a generic declaration covers every specialization. Aliases reuse
## the target type's codec without separate registration; `ref object` owns its
## own declaration and rejects `nil` without explicit optionality (such as
## `Opt[T]`). For external types, attach a field codec, wrap them in a local
## nominal type, or define explicit `serialize`/`deserialize` overloads.
## See [annotations](plugin/markers.html) for naming, defaults and field hooks.
{.feature: "staticContracts".}
import sersir/[core, borrow, layout]
import sersir/plugin/markers
from sersir/codecs import ssForwarder
export markers except CodecSite, ssWriteBody, ssReadBody, ssReadBodyWith, ssPlanDump,
    ssCheckBinding, ssCheckConst, ssBindExpr, ssHasMarker, ssCheckViaCycle, ssCheckVia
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
proc ssWriteFlag*[T: object](x: T): writeFlag((T, ), Registration) =
  discard
proc ssReadFlag*[T: object](x: T): readFlag((T, ), Registration) =
  discard
proc ssWriteFlag*[T: object](x: ref T): writeFlag((ref T, ), Registration) =
  discard
proc ssReadFlag*[T: object](x: ref T): readFlag((ref T, ), Registration) =
  discard

type
  WriteMarked = concept
    proc ssWriteFlag(x: Self): Registration
  ReadMarked = concept
    proc ssReadFlag(x: Self): Registration

proc serialize*[ssAdapter: Serializer; T: WriteMarked](ssWriter: var ssAdapter; ssObj: T)
    {.ssForwarder, raises: SerdeFailure.} =
  ## Write one value of a model marked with `serde` or `serialize`.
  ssWriteBody((T, ), "", CodecSite[T], (ssWriter, ssObj), (ssAdapter, ))

proc deserialize*[ssAdapter: Deserializer; T: ReadMarked](ssReader: var ssAdapter; ssType: typedesc[T]): T
    {.ssForwarder, raises: SerdeFailure.} =
  ## Read one value of a model marked with `serde` or `deserialize`.
  ssReadBody((T, ), "", CodecSite[T], (ssReader, result), (ssAdapter, ))
