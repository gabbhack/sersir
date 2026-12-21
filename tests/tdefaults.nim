import sersir, named, std/[assertions, result]
from settings import Record, Account, Role, plain

func default(t: typedesc[Role]): Role = Role.admin
func value(n: int): int = 77
func `+`(a, b: int): int =
  if a == 1 and b == 2: 77
  else: system.`+`(a, b)

var empty = script(@[], @[])
let record = decode(empty, Record).get(default(Record))
assert record.member == 7 and record.member == plain()
assert record.amount == 3 and record.own.cents == 7 and record.named == 4
let a = decode(empty, Account).get(default(Account))
assert a.implicit == Role.user and a.excluded == Role.user
assert a.explicit == Role.user and a.writeOnly == Role.user
assert a.count == 0 and a.pair == (0, 0) and a.nums[1] == 0

type
  Mode = enum easy, hard
  State {.serde.} = object
    case
    of Wait: discard
    of Start: n: int
  Config {.serde.} = object
    point {.defaultValue: (2, 4).}: (int, int)
    coord {.defaultValue: (x: 2, y: 4).}: tuple[x: int, y: int]
    mode {.defaultValue: Mode.hard.}: Mode
    job {.defaultValue: State.Start(n: 4).}: State
    amount {.defaultValue: 1 + 2.}: int

let v = decode(empty, Config).get(default(Config))
assert v.point == (2, 4) and v.coord.x == 2 and v.coord.y == 4
assert v.mode == Mode.hard and v.amount == 77
case v.job
of Start(n): assert n == 4
else: assert false
