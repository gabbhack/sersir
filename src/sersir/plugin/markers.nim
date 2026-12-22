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

template ssWriteBody*[T](model: typedesc[T]; site: static[string]; context: typed)
    {.plugin: "derivecodec".}
template ssReadBody*[T](model: typedesc[T]; site: static[string]; context: typed)
    {.plugin: "derivecodec".}
template ssCheckBinding*(owner, label: static[string]; candidate: typed; head: varargs[typed])
    {.plugin: "derivecodec".}
template ssBindExpr*(client: static[string]; body: untyped; names: typed; receivers: varargs[typed]): untyped {.plugin: "derivecodec".}

# An unconstrained formal competes with the model's overloads without
# converting its arguments. It never occurs in the selected expression.
type NoExact = object
template ssExact*[A](a: A): NoExact = NoExact()
template ssExact*[A, B](a: A; b: B): NoExact = NoExact()
template ssExact*[A, B, C](a: A; b: B; c: C): NoExact = NoExact()

template ssPrefer*(own, probe, both: untyped): untyped {.untyped.} =
  when not compiles(own): both
  elif compiles(probe):
    when probe is NoExact and compiles(both): both
    else: own
  else: own
