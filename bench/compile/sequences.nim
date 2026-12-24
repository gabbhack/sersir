## Same values and sequence lengths in each format. Compare the full result
## before timing. The measured result observes both ends and the length.
import sersir, sersir_json, sersir_msgpack, sersir_postcard, measure

var
  json {.threadvar.}: string
  msg {.threadvar.}: seq[byte]
  post {.threadvar.}: seq[byte]

func observe(xs: seq[int]): int = xs[0] + xs[xs.high] + xs.len

proc readJson(): int =
  try: result = observe(fromJson(json, seq[int]))
  except SerdeFailure as failure: panic diagnostic(failure).message

proc readMsg(): int =
  try: result = observe(fromMsgPack(msg, seq[int]))
  except SerdeFailure as failure: panic diagnostic(failure).message

proc readPost(): int =
  try: result = observe(fromPostcard(post, seq[int]))
  except SerdeFailure as failure: panic diagnostic(failure).message

proc batch(n, iterations: int) {.raises: SerdeFailure.} =
  var xs: seq[int] = @[]
  for i in 0 ..< n: xs.add i mod 32
  json = toJson(xs)
  msg = toMsgPack(xs)
  post = toPostcard(xs)
  if fromJson(json, seq[int]) != xs or fromMsgPack(msg, seq[int]) != xs or fromPostcard(post, seq[int]) != xs:
    panic "sequence changed"
  measure("json/" & $n, iterations, readJson)
  measure("msgpack/" & $n, iterations, readMsg)
  measure("postcard/" & $n, iterations, readPost)

try:
  batch(8, 20000)
  batch(1024, 400)
except SerdeFailure as failure: panic diagnostic(failure).message
