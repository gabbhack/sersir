## Model annotations and explicit registration share one typed NIF generator.
import sersir/[core, borrow, layout]
from std/result import Result, Ok, Err
export core, borrow, layout, Result, Ok, Err

# Type options live inside the direction marker. Nimony preserves untyped
# pragma arguments. Keep the two directional names distinct from codec calls.
template serde*(options: varargs[untyped]) {.pragma.}
template serialize*() {.pragma.}
template deserialize*() {.pragma.}

# Type options for explicit registration. Use one grouped pragma when a type
# needs several options: Nimony 0.6.5 drops subsequent custom type pragmas.
template serdeOptions*(options: varargs[untyped]) {.pragma.}
template renameAll*(style: untyped) {.pragma.}
template skipPrivate*() {.pragma.}
template skipPrivateSerializing*() {.pragma.}
template skipPrivateDeserializing*() {.pragma.}
template denyUnknownFields*() {.pragma.}
template onUnknownKeys*(hook: untyped) {.pragma.}

# Field annotations. defaultValue also applies to the whole record.
template renamed*(name: untyped) {.pragma.}
template renameSerialize*(name: untyped) {.pragma.}
template renameDeserialize*(name: untyped) {.pragma.}
template aliases*(names: varargs[untyped]) {.pragma.}
template defaultValue*(value: varargs[untyped]) {.pragma.}
template skipped*() {.pragma.}
template skipSerializing*() {.pragma.}
template skipDeserializing*() {.pragma.}
template skipSerializeIf*(predicate: untyped) {.pragma.}
template serializeWith*(writer: untyped) {.pragma.}
template deserializeWith*(reader: untyped) {.pragma.}
template deserWith*(codec: untyped) {.pragma.}
template untagged*() {.pragma.}

# Pass a symbol from this module so the plugin can distinguish our pragmas
# from unrelated annotations with the same spelling, even after re-export.
type SersirOrigin* = object
template writeFlag[T, U](model: typedesc[T]; origin: typedesc[U]): typedesc
    {.plugin: "plugin/derivecodec".}
template readFlag[T, U](model: typedesc[T]; origin: typedesc[U]): typedesc
    {.plugin: "plugin/derivecodec".}

# Concepts inspect signatures, not bodies. The plugin returns bool only when
# the model opts into that direction. Never install a catch-all object codec.
proc ssWriteFlag*[T: object](x: T): writeFlag(T, SersirOrigin) {.untyped.} =
  default(writeFlag(T, SersirOrigin))
proc ssReadFlag*[T: object](x: T): readFlag(T, SersirOrigin) {.untyped.} =
  default(readFlag(T, SersirOrigin))
proc ssWriteFlag*[T: object](x: ref T): writeFlag(T, SersirOrigin) {.untyped.} =
  default(writeFlag(T, SersirOrigin))
proc ssReadFlag*[T: object](x: ref T): readFlag(T, SersirOrigin) {.untyped.} =
  default(readFlag(T, SersirOrigin))

type
  WriteMarked = concept
    proc ssWriteFlag(x: Self): bool
  ReadMarked = concept
    proc ssReadFlag(x: Self): bool

template ssWriteBody*[T, U](model: typedesc[T]; origin: typedesc[U]; site: static[string])
    {.plugin: "plugin/derivecodec".}
template ssReadBody*[T, U](model: typedesc[T]; origin: typedesc[U]; site: static[string])
    {.plugin: "plugin/derivecodec".}

proc serialize*[ssAdapter: Serializer; T: WriteMarked](ssWriter: var ssAdapter; ssObj: T)
    {.untyped, raises: SerdeFailure.} =
  ssWriteBody(T, SersirOrigin, "")

proc deserialize*[ssAdapter: Deserializer; T: ReadMarked](ssReader: var ssAdapter; ssType: typedesc[T]): T
    {.untyped, raises: SerdeFailure.} =
  ssReadBody(T, SersirOrigin, "")

# Register named types, generic families or individual specializations.
# Emit only the requested overloads; instantiate bodies on demand.
template deriveSerde*(models: varargs[typed]) {.plugin: "plugin/derivecodec".}
template deriveSerialize*(models: varargs[typed]) {.plugin: "plugin/derivecodec".}
template deriveDeserialize*(models: varargs[typed]) {.plugin: "plugin/derivecodec".}
