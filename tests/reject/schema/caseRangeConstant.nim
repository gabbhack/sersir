# id: caseRangeConstant
# mode: check
# category: schema
# expect: sersir: case range requires bool literals or enum members on Job.phase
import sersir, packed
type Phase = enum start, busy, done
const first = start
type Job {.serde.} = object
  case phase: Phase
  of first .. busy: code: int
  else: detail: int
var w: PackedWriter
discard encode(w, Job(phase: start, code: 1))
