## Negative owner module: imports UnixSeconds without re-exporting it (#4).
import sersir, s23time, s23unix
export DateTime

type
  UnexportedWithEvent* {.serde.} = object
    at* {.with(UnixSeconds).}: DateTime

  UnexportedQualified* {.serialize.} = object
    at* {.with(s23unix.UnixSeconds).}: DateTime

proc makeUnexportedWithEvent*(): UnexportedWithEvent =
  UnexportedWithEvent(at: DateTime(unix: 1, iso: "u:1"))
