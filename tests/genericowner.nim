import sersir, named, checkcalls

func nextValue*[N: static[int]](): int = N + 1

type Row*[N: static[int]] {.serde.} = object
  first* {.skipped, defaultValue(N).}: int
  second* {.skipped, defaultWith(nextValue[N]).}: int
  value*: int

include genericfragment

proc localDefault*(): int =
  var fields = script(@[], @[])
  result = must(decode(fields, IncludedRow[2])).value
