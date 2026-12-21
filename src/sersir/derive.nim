## Opt-in derivation. No format, file I/O or plugin runtime in model code.
import sersir
import sersir/layout
export sersir, layout

template serde*(body: untyped) {.plugin: "plugin/derivecodec".}
