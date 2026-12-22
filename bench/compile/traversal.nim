## Supplemental release fixtures for the collection dispatch paths. Keep one
## entry per table so wire equality is independent of table iteration order.
import sersir, sersir/maps, sersir_json, sersir_msgpack, std/tables, measure

proc sequence(): int =
  const input = """["first string longer than inline storage","second string longer than inline storage"]"""
  try:
    let xs = fromJson(input, seq[string])
    let wire = toJson(xs)
    if wire != input: panic "sequence changed"
    result = wire.len
  except SerdeFailure as e: panic diagnostic(e).message

proc fixed(): int =
  const input = [0x94'u8, 1, 2, 3, 4]
  try:
    let xs = fromMsgPack(input, array[4, int])
    if xs != [1, 2, 3, 4]: panic "array changed"
    result = xs[0] + xs[3]
  except SerdeFailure as e: panic diagnostic(e).message

proc named(): int =
  const input = """{"k":[1,2,3,4]}"""
  try:
    let xs = fromJson(input, Table[string, seq[int]])
    let wire = toJson(xs)
    if wire != input: panic "named map changed"
    result = wire.len
  except SerdeFailure as e: panic diagnostic(e).message

proc nativeMap(): int =
  const input = [0x81'u8, 5, 0x94, 1, 2, 3, 4]
  try:
    let xs = fromMsgPack(input, Table[int, seq[int]])
    let wire = toMsgPack(xs)
    if wire.len != input.len: panic "map length changed"
    for i, b in input:
      if wire[i] != b: panic "map changed"
    result = wire.len
  except SerdeFailure as e: panic diagnostic(e).message

measure("sequence", 3000, sequence)
measure("fixed", 10000, fixed, noAlloc = true)
measure("named", 3000, named)
measure("map", 3000, nativeMap)
