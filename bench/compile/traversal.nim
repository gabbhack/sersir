## Supplemental release fixtures for the collection dispatch paths. Keep one
## entry per table so wire equality is independent of table iteration order.
import sersir, sersir/maps, sersir_json, sersir_msgpack, std/tables, measure

proc sequence(): int =
  const input = """["first string longer than inline storage","second string longer than inline storage"]"""
  case fromJson(input, seq[string])
  of Ok(xs):
    case toJson(xs)
    of Ok(wire):
      if wire != input: panic "sequence changed"
      result = wire.len
    of Err(e): panic e.message
  of Err(e): panic e.message

proc fixed(): int =
  const input = [0x94'u8, 1, 2, 3, 4]
  case fromMsgPack(input, array[4, int])
  of Ok(xs):
    if xs != [1, 2, 3, 4]: panic "array changed"
    result = xs[0] + xs[3]
  of Err(e): panic e.message

proc named(): int =
  const input = """{"k":[1,2,3,4]}"""
  case fromJson(input, Table[string, seq[int]])
  of Ok(xs):
    case toJson(xs)
    of Ok(wire):
      if wire != input: panic "named map changed"
      result = wire.len
    of Err(e): panic e.message
  of Err(e): panic e.message

proc nativeMap(): int =
  const input = [0x81'u8, 5, 0x94, 1, 2, 3, 4]
  case fromMsgPack(input, Table[int, seq[int]])
  of Ok(xs):
    case toMsgPack(xs)
    of Ok(wire):
      if wire.len != input.len: panic "map length changed"
      for i, b in input:
        if wire[i] != b: panic "map changed"
      result = wire.len
    of Err(e): panic e.message
  of Err(e): panic e.message

measure("sequence", 3000, sequence)
measure("fixed", 10000, fixed, noAlloc = true)
measure("named", 3000, named)
measure("map", 3000, nativeMap)
