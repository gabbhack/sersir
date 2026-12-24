import sersir_json/writer
import sersir, sersir/maps, sersir_json
import std/[opt, tables, syncio]
type
  Ticket = object
    id: int
  Pair {.serde.} = object
    x, y: Ticket
  Wide {.serde.} = object
    a, b, c, d, e, f, g, h, i, j, k, l, m, n, o, p: Ticket
  Union {.serde.} = object
    case
    of One: v: Ticket
    of Nothing: discard
var copies, dups: int
proc `=copy`(dest: var Ticket; src: Ticket) {.sideEffect.} =
  inc copies
  dest.id = src.id
proc `=dup`(src: Ticket): Ticket {.sideEffect.} =
  inc dups
  result = Ticket(id: src.id)
proc `=destroy`(x: Ticket) = discard
func `=wasMoved`(x: var Ticket) {.nodestroy, inline.} = x.id = 0
proc serialize*[S: Serializer](s: var S; x: Ticket) {.raises: SerdeFailure.} =
  s.writeInt(int64(x.id))
proc deserialize*[D: Deserializer](d: var D; t: typedesc[Ticket]): Ticket {.raises: SerdeFailure.} =
  result = Ticket(id: int(d.readInt()))
proc report(name, mode: string) =
  echo name, " ", mode, " copies=", copies, " dups=", dups
  copies = 0
  dups = 0
proc probe[T: Serializable[JsonWriter[string]]](name: string; x: T) {.raises: SerdeFailure.} =
  report(name, "read")
  let encoded = toJson(x)
  if encoded.len == 0: panic "empty output"
  report(name, "write")

try:
  probe("simple", fromJson("1", Ticket))
  probe("seq", fromJson("[1,2,3]", seq[Ticket]))
  probe("opt", fromJson("1", Opt[Ticket]))
  probe("array", fromJson("[1,2]", array[2, Ticket]))
  probe("tuple", fromJson("[1,2]", (Ticket, Ticket)))
  probe("map", fromJson("""{"a":1,"b":2,"c":3}""", Table[string, Ticket]))
  probe("derive", fromJson("""{"x":1,"y":2}""", Pair))
  probe("wide", fromJson("""{"a":1,"b":2,"c":3,"d":4,"e":5,"f":6,"g":7,"h":8,"i":9,"j":10,"k":11,"l":12,"m":13,"n":14,"o":15,"p":16}""", Wide))
  probe("variant", fromJson("""{"One":{"v":1}}""", Union))
except SerdeFailure as failure: panic diagnostic(failure).message
{.feature: "assumeSync".}
