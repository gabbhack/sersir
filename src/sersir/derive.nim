## Model annotations and explicit registration share one typed NIF generator.
import sersir/[core, borrow, layout]
import sersir/plugin/markers
from std/result import Result, Ok, Err
export markers except ssWriteBody, ssReadBody, ssCheckHook
export core, borrow, Result, Ok, Err

template writeFlag[T](model: typedesc[T]): typedesc
    {.plugin: "plugin/derivecodec".}
template readFlag[T](model: typedesc[T]): typedesc
    {.plugin: "plugin/derivecodec".}

# Concepts inspect signatures, not bodies. The plugin returns bool only when
# the model opts into that direction. Never install a catch-all object codec.
proc ssWriteFlag*[T: object](x: T): writeFlag(T) {.untyped.} =
  default(writeFlag(T))
proc ssReadFlag*[T: object](x: T): readFlag(T) {.untyped.} =
  default(readFlag(T))
proc ssWriteFlag*[T: object](x: ref T): writeFlag(T) {.untyped.} =
  default(writeFlag(T))
proc ssReadFlag*[T: object](x: ref T): readFlag(T) {.untyped.} =
  default(readFlag(T))

type
  WriteMarked = concept
    proc ssWriteFlag(x: Self): bool
  ReadMarked = concept
    proc ssReadFlag(x: Self): bool

proc serialize*[ssAdapter: Serializer; T: WriteMarked](ssWriter: var ssAdapter; ssObj: T)
    {.untyped, raises: SerdeFailure.} =
  ssWriteBody(T, "")

proc deserialize*[ssAdapter: Deserializer; T: ReadMarked](ssReader: var ssAdapter; ssType: typedesc[T]): T
    {.untyped, raises: SerdeFailure.} =
  ssReadBody(T, "")

# Register named types, generic families or individual specializations.
# Emit only the requested overloads; instantiate bodies on demand.
template deriveSerde*(models: varargs[typed]) {.plugin: "plugin/derivecodec".}
template deriveSerialize*(models: varargs[typed]) {.plugin: "plugin/derivecodec".}
template deriveDeserialize*(models: varargs[typed]) {.plugin: "plugin/derivecodec".}
