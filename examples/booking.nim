## A time window travels as two minutes since midnight in a single array.
import std/[assertions, syncio]
import sersir, sersir_json

type TimeWindow = object
  startMinute, endMinute: int

proc checkWindow(w: TimeWindow) {.raises: SerdeFailure.} =
  atPath("0"):
    if w.startMinute < 0 or w.startMinute >= 1440:
      reject(outOfRange, "start must fall within the day")
  atPath("1"):
    if w.endMinute <= w.startMinute or w.endMinute > 1440:
      reject(invalidValue, "end must follow start and stay within the day")

proc serialize[S: Serializer](s: var S; w: TimeWindow) {.raises: SerdeFailure.} =
  checkWindow(w)
  serialize(s, (w.startMinute, w.endMinute))

proc deserialize[D: Deserializer](d: var D; t: typedesc[TimeWindow]): TimeWindow {.raises: SerdeFailure.} =
  let pair = deserialize(d, (int, int))
  result = TimeWindow(startMinute: pair[0], endMinute: pair[1])
  checkWindow(result)

type Booking {.serde.} = object
  case
  of Reserve:
    room: string
    window: TimeWindow
  of Cancel:
    ticket: int

try:
  let request = fromJson("""{"Reserve":{"room":"A3","window":[540,600]}}""", Booking)
  let output = toJson(request)
  assert output == """{"Reserve":{"room":"A3","window":[540,600]}}"""
  assert toJson(Booking.Cancel(ticket: 17)) == """{"Cancel":{"ticket":17}}"""
  echo output
except SerdeFailure as failure:
  panic diagnostic(failure).message

try:
  discard fromJson("""{"Reserve":{"room":"A3","window":[600,540]}}""", Booking)
  panic "expected a reversed window to fail"
except SerdeFailure as failure:
  let e = diagnostic(failure)
  assert e.kind == invalidValue and e.path == "/Reserve/window/1"
