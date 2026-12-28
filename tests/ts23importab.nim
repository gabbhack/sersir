## A73: Foreign DateTime with UnixSeconds + IsoText (import order A -> B).
import checkcalls, std/assertions
import sersir, named, packed
import s23time, s23unix, s23iso

# DateTime must remain globally unmarked / non-serializable without with(C).
when DateTime is Serializable[PackedWriter]:
  {.error: "foreign DateTime must not gain a global writer".}
when DateTime is Deserializable[PackedReader]:
  {.error: "foreign DateTime must not gain a global reader".}

type Event {.serde.} = object
  createdAt {.with(UnixSeconds).}: DateTime
  updatedAt {.with(IsoText).}: DateTime

unixWrites = 0
unixReads = 0
isoWrites = 0
isoReads = 0

var d = script(@["createdAt", "updatedAt"], @[170], @["2026-12-25"])
let ev = must(decode(d, Event))
assert ev.createdAt.unix == 170 and ev.updatedAt.iso == "2026-12-25"
assert unixReads == 1 and isoReads == 1

var w = default(PackedWriter)
let wire = must(encode(w, ev))
assert unixWrites == 1 and isoWrites == 1
var pr = reader(wire)
let back = must(decode(pr, Event))
assert back.createdAt.unix == 170 and back.updatedAt.iso == "2026-12-25"
assert unixReads == 2 and isoReads == 2
