import checkcalls
import sersir, named, std/[assertions, opt]
from settings import Record, Account, Role, plain

func default(t: typedesc[Role]): Role = Role.admin
func value(n: int): int = 77
func `+`(a, b: int): int =
  if a == 1 and b == 2: 77
  else: system.`+`(a, b)

var empty = script(@[], @[])
let record = must(decode(empty, Record))
assert record.member == 7 and record.member == plain()
assert record.amount == 3 and record.own.cents == 7 and record.named == 4
let a = must(decode(empty, Account))
assert a.implicit == Role.guest and a.excluded == Role.guest
assert a.explicit == Role.user and a.writeOnly == Role.guest
assert a.count == 0 and a.pair == (0, 0) and a.nums[1] == 0

func plusOne(n: int): int = system.`+`(n, 1)

type
  Mode = enum easy, hard
  State {.serde.} = object
    case
    of Wait: discard
    of Start: n: int

const
  DefaultPoint = (2, 4)
  DefaultCoord = (x: 2, y: 4)

func makeJob(): State = State.Start(n: 4)
func makeAmount(): int = 1 + 2
func makeExplicit(): int = system.`+`(1, 2)
func makeLimited(): int = system.high(int)
func makeOption(): Opt[int] = opt.some(3)
func makeQualified(): int = plusOne(4)

type
  Config {.serde.} = object
    point {.defaultValue: DefaultPoint.}: (int, int)
    coord {.defaultValue: DefaultCoord.}: tuple[x: int, y: int]
    mode {.defaultValue: Mode.hard.}: Mode
    job {.defaultWith(makeJob).}: State
    amount {.defaultWith(makeAmount).}: int
    explicit {.defaultWith(makeExplicit).}: int
    limited {.defaultWith(makeLimited).}: int
    option {.defaultWith(makeOption).}: Opt[int]
    qualified {.defaultWith(tdefaults.makeQualified).}: int

let v = must(decode(empty, Config))
assert v.point == (2, 4) and v.coord.x == 2 and v.coord.y == 4
assert v.mode == Mode.hard and v.amount == 77
assert v.explicit == 3 and v.limited == high(int)
assert v.option.get(0) == 3 and v.qualified == 5
case v.job
of Start(n): assert n == 4
else: assert false

# An enum alias resolves to the underlying enum member; constructors use defaultWith.
type
  ModeAlias = Mode
  Choice = ModeAlias
  Task[T] {.serde.} = object
    case
    of Idle: discard
    of Run: n: T
  IntTask = Task[int]

func makeTask(): Task[int] = IntTask.Run(n: 4)

type
  Aliased {.serde.} = object
    mode {.defaultValue: Choice.hard.}: Choice
    job {.defaultWith(makeTask).}: Task[int]

let aliased = must(decode(empty, Aliased))
assert aliased.mode == Mode.hard
case aliased.job
of Run(n): assert n == 4
else: assert false
