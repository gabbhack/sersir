## The API uses whole seconds. The scheduler uses milliseconds.
import std/[assertions, syncio]
import sersir, sersir_json

type
  Delay {.serde(via(int)).} = object
    milliseconds: int
  RetryPolicy {.serde(renameAll(SnakeCase)).} = object
    retryAfter: Delay

const maxSeconds = 86400

proc fromWire(seconds: int; t: typedesc[Delay]): Delay {.raises: SerdeFailure.} =
  if seconds < 0 or seconds > maxSeconds:
    reject(outOfRange, "retry delay must be between zero and one day")
  Delay(milliseconds: seconds * 1000)

proc toWire(delay: Delay; t: typedesc[int]): int {.raises: SerdeFailure.} =
  if delay.milliseconds < 0 or delay.milliseconds > maxSeconds * 1000:
    reject(outOfRange, "retry delay must be between zero and one day")
  if delay.milliseconds mod 1000 != 0:
    reject(invalidValue, "retry delay must be a whole number of seconds")
  delay.milliseconds div 1000

try:
  let policy = fromJson("""{"retry_after":2}""", RetryPolicy)
  assert policy.retryAfter.milliseconds == 2000
  let output = toJson(policy)
  assert output == """{"retry_after":2}"""
  echo output
except SerdeFailure as failure:
  panic diagnostic(failure).message

try:
  discard toJson(RetryPolicy(retryAfter: Delay(milliseconds: 1500)))
  panic "expected a fractional delay to fail"
except SerdeFailure as failure:
  let e = diagnostic(failure)
  assert e.kind == invalidValue and e.path == "/retry_after"
