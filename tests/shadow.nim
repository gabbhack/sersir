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
func increase(): int = 6
var abs*: proc(): int {.nimcall, noSideEffect.} = increase
func omit*(x: int): bool = x == 0
func makeEmpty*(): Point = Point()
func makeKey*(): Key = Key(7)
func makeApplied*(): Id[int] = Id[int](8)
func makeNumber*(): Natural = Natural(9)
func makeSize*(): len = len(10)
func makeOption*(): Opt = Opt()

type
  Entry* {.deserialize.} = object
    plain* {.defaultWith(read).}: int
    expanded* {.defaultWith(take).}: int
    indirect* {.defaultWith(abs).}: int
    empty* {.defaultWith(makeEmpty), skipDeserializing.}: Point
    key* {.defaultWith(makeKey), skipDeserializing.}: Key
    applied* {.defaultWith(makeApplied), skipDeserializing.}: Id[int]
  Other* = object
    number* {.defaultWith(makeNumber), skipped.}: Natural
    size* {.defaultWith(makeSize), skipped.}: len
    option* {.defaultWith(makeOption), skipped.}: Opt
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
