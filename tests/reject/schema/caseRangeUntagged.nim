# id: caseRangeUntagged
# mode: check
# category: schema
# expect: sersir: untagged needs one selector per branch on Job.phase
import sersir, named
type
  Phase = enum start, busy, done
  Job {.serde.} = object
    case phase {.untagged.}: Phase
    of start .. busy: code: int
    else: detail: int
var r = script(@["code"], @[1])
discard decode(r, Job)
