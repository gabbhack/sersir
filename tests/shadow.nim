## The file stem is a value, not a way to qualify a model declaration.
{.feature: "assumeSync".} # Single-threaded proc-variable fixture.
import checkcalls
import sersir, named, std/assertions

type
  Point* = object
    x*: int
  Key* = distinct int
  Id*[T] = distinct T
  Natural* = distinct int
  len* = distinct int
  Opt* = object
    x*: int

const shadow = Point(x: 7)
func read*(p: Point = Point()): int = p.x
template take*(p: Point = Point(x: 1)): int = p.x
func increase(x: int): int = x + 1
var abs*: proc(x: int): int {.nimcall, noSideEffect.} = increase
func omit*(x: int): bool = x == 0

type
  Entry* {.deserialize.} = object
    plain* {.defaultValue: read().}: int
    expanded* {.defaultValue: take().}: int
    indirect* {.defaultValue: abs(5).}: int
    empty* {.defaultValue: Point(), skipDeserializing.}: Point
    key* {.defaultValue: Key(7), skipDeserializing.}: Key
    applied* {.defaultValue: Id[int](8), skipDeserializing.}: Id[int]
  Other* = object
    number* {.defaultValue: Natural(9), skipped.}: Natural
    size* {.defaultValue: len(10), skipped.}: len
    option* {.defaultValue: Opt(), skipped.}: Opt
    visible* {.defaultValue.}: int
  OtherOut* = object
    number* {.skipped.}: Natural
    size* {.skipped.}: len
    option* {.skipped.}: Opt
    visible* {.skipSerializeIf(omit).}: int

deriveDeserialize(Other)
deriveSerialize(OtherOut)

proc check*(a: Entry; b: Other) =
  assert a.plain == 0 and a.expanded == 1 and a.empty.x == 0
  assert a.indirect == 6
  assert int(a.key) == 7 and int(a.applied) == 8
  assert int(b.number) == 9 and int(b.size) == 10 and b.option.x == 0

proc local*() =
  var empty = script(@[], @[])
  check(must(decode(empty, Entry)), must(decode(empty, Other)))
  var keys = KeyWriter()
  assert must(encode(keys, OtherOut())) == @[]
