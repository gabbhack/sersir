# Expected: the first read is legal. No second call or write follows it.
type Reader = object
  input: openArray[char]
  reads: int

proc next(r: var Reader): openArray[char] {.readonlyView.} =
  inc r.reads
  result = r.input

proc size(r: var Reader): int =
  when defined(control):
    result = next(r).len
  else:
    let chunk = next(r)
    result = chunk.len
