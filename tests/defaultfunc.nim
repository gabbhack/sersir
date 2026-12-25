import sersir, named, std/assertions

func default*(t: typedesc[bool]): bool = true
func enabled*(): bool = default(bool)

type
  Flags* {.deserialize.} = object
    implicit* {.defaultValue.}: bool
    explicit* {.defaultValue: default(bool).}: bool
    builtin* {.defaultValue: system.default(bool).}: bool
    factory* {.defaultValue: enabled().}: bool
    discarded* {.skipDeserializing.}: bool
    ignored* {.skipped.}: bool
  Base*[T] {.serde(defaultValue).} = object of RootObj
    inherited*: T
    specialized* {.defaultValue: system.default(T).}: T

proc local*() =
  var empty = script(@[], @[])
  try:
    let m = decode(empty, Flags)
    assert not m.implicit and m.explicit and not m.builtin and m.factory
    assert not m.discarded and not m.ignored
  except SerdeFailure as failure: panic diagnostic(failure).message
