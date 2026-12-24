## ASCII JSON documents just below, at and above the 4 KiB flush threshold.
## Include the quotes in the wire length. Do not time construction or validation.
import std/[strutils, streams]
import sersir, sersir_json, sersir_json/io, measure

var payload {.threadvar.}: string

proc write(): int =
  try: result = writeJson(newStringStream(), payload)
  except SerdeFailure as failure: panic diagnostic(failure).message

proc batch(size, iterations: int) {.raises: SerdeFailure.} =
  payload = repeat("a", size - 2)
  let stream = newStringStream()
  if writeJson(stream, payload) != size or stream.data != "\"" & payload & "\"":
    panic "stream output changed"
  measure("bytes/" & $size, iterations, write)

try:
  batch(64, 8000)
  for n in 4095 .. 4097: batch(n, 400)
  batch(8192, 200)
  batch(32768, 50)
except SerdeFailure as failure: panic diagnostic(failure).message
