## Declarative entry points only. Also imported by the plugin to bind its
## own symbols. Do not instantiate the marker concepts in this module.
# Type options live inside the direction marker. Nimony preserves untyped
# pragma arguments. Keep the two directional names distinct from codec calls.
template serde*(options: varargs[untyped]) {.pragma.}
template serialize*() {.pragma.}
template deserialize*() {.pragma.}

# Type options for explicit registration. Use one grouped pragma when a type
# needs several options: Nimony 0.6.5 drops subsequent custom type pragmas.
template serdeOptions*(options: varargs[untyped]) {.pragma.}
template transparent*() {.pragma.}
template renameAll*(style: untyped) {.pragma.}
template skipPrivate*() {.pragma.}
template skipPrivateSerializing*() {.pragma.}
template skipPrivateDeserializing*() {.pragma.}
template denyUnknownFields*() {.pragma.}
template onUnknownKeys*(hook: untyped) {.pragma.}

# Field and model operations.
template validate*(hook: untyped) {.pragma.}
template fromWire*(wire, hook: untyped) {.pragma.}
template tryFrom*(wire, hook: untyped) {.pragma.}
template into*(hook: untyped) {.pragma.}
template tryInto*(hook: untyped) {.pragma.}

# Field annotations. defaultValue and untagged also apply to types.
template flatten*() {.pragma.}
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

# A compiler-owned module witness for both derivation paths. Specialize
# once per model, not once per backend, direction or adapter. No value
# of this type is constructed.
type CodecSite*[T] = object

template ssWriteBody*[T](model: typedesc[T]; site: static[string]; context: typed)
    {.plugin: "derivecodec".}
template ssReadBody*[T](model: typedesc[T]; site: static[string]; context: typed)
    {.plugin: "derivecodec".}
template ssHasMarker*(candidate: typed; marker: untyped): untyped {.plugin: "derivecodec".}
template ssCheckBinding*(owner, label: static[string]; candidate: typed; head: varargs[typed])
    {.plugin: "derivecodec".}
template ssBindExpr*(client: static[string]; body: untyped; names: typed; receivers: varargs[typed]): untyped
    {.plugin: "derivecodec".}
template ssRegister*(op: static[string]; models: varargs[typed]) {.plugin: "derivecodec".}
