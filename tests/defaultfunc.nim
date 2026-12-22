import sersir, named, std/assertions

func default*(t: typedesc[bool]): bool = true
func enabled*(): bool = default(bool)

type
  Flags* {.serde.} = object
    implicit* {.defaultValue.}: bool
    explicit* {.defaultValue: default(bool).}: bool
    builtin* {.defaultValue: system.default(bool).}: bool
    factory* {.defaultValue: enabled().}: bool
    discarded* {.skipDeserializing.}: bool
    ignored* {.skipped.}: bool
  Base*[T] {.serde(defaultValue).} = object of RootObj
    inherited*: T
    specialized* {.defaultValue: default(T).}: T

proc local*() =
  var empty = script(@[], @[])
  case decode(empty, Flags)
  of Ok(m):
    assert m.implicit and m.explicit and not m.builtin and m.factory
    assert m.discarded and m.ignored
  of Err(e): assert false, e.message
