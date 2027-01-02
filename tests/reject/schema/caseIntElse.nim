# id: caseIntElse
# mode: check
# category: schema
# expect: sersir: else needs a bool or enum selector on Job.kind
import sersir, named
type Job {.serde.} = object
  case kind: int
  of 1: code: int
  else: detail: int
var r = script(@[], @[])
discard decode(r, Job)
