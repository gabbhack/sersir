## The first default comes from this client. The factory must still bind in genericowner.
import std/assertions
import sersir, checkcalls, named, packed
from genericowner import Row, IncludedRow, localDefault

func nextValue*[N: static[int]](): int = 99

var fields = script(@["value"], @[3])
let a = must(decode(fields, Row[7]))
assert a.first == 7 and a.second == 8 and a.value == 3

var bytes = reader([4'u8])
let b = must(decode(bytes, Row[12]))
assert b.first == 12 and b.second == 13 and b.value == 4

var empty = script(@[], @[])
let included = must(decode(empty, IncludedRow[5]))
let local = localDefault()
assert included.value == 6 and local == 3
