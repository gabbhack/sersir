## S14 / A39 binary slice invariant tests: exact length boundary, truncation,
## overflow-safe bounds, atomic pos advance, and borrowed view lifetime.
import std/assertions
import sersir, sersir/binary

template expectErr(body: untyped; expectedKind: ErrorKind; expectedMsg: string) =
  var failed = false
  try:
    discard body
  except SerdeFailure as e:
    let d = diagnostic(e)
    assert d.kind == expectedKind, "got kind=" & $d.kind & " msg=" & d.message
    assert d.message == expectedMsg, "got msg=" & d.message
    failed = true
  assert failed, "expected failure: " & expectedMsg

# 1. Exact boundary slices (non-empty and empty at start, middle, end).
let raw = [byte('h'), byte('i'), byte('!'), 0xff'u8]
var pos = 0
try:
  let zeroStart = takeBytes(raw, pos, 0)
  assert zeroStart.len == 0 and pos == 0
  let prefix = takeUtf8(raw, pos, 3)
  assert prefix.len == 3 and pos == 3
  assert raw.chars.slice(prefix) == ['h', 'i', '!']
  let tail = takeBytes(raw, pos, 1)
  assert tail.len == 1 and pos == 4
  assert raw.slice(tail) == [0xff'u8]
  let zeroEnd = takeBytes(raw, pos, 0)
  assert zeroEnd.len == 0 and pos == 4
  let zeroUtf8End = takeUtf8(raw, pos, 0)
  assert zeroUtf8End.len == 0 and pos == 4
except SerdeFailure as e:
  panic diagnostic(e).message

# 2. Truncation 1 byte past end must fail with invalidSyntax and leave pos unchanged.
pos = 3
expectErr(takeBytes(raw, pos, 2), invalidSyntax, "range outside input")
assert pos == 3

pos = 4
expectErr(takeBytes(raw, pos, 1), invalidSyntax, "range outside input")
assert pos == 4

pos = 2
expectErr(takeUtf8(raw, pos, 3), invalidSyntax, "range outside input")
assert pos == 2

# 3. Overflow-safe bounds and negative lengths/offsets.
pos = 1
expectErr(takeBytes(raw, pos, high(int)), invalidSyntax, "range outside input")
assert pos == 1

pos = 1
expectErr(takeBytes(raw, pos, -1), invalidSyntax, "range outside input")
assert pos == 1

pos = -1
expectErr(takeBytes(raw, pos, 0), invalidSyntax, "range outside input")
assert pos == -1

pos = 5
expectErr(takeBytes(raw, pos, 0), invalidSyntax, "range outside input")
assert pos == 5

# 4. Invalid UTF-8 at exact boundary fails with invalidSyntax and leaves pos unchanged.
pos = 0
expectErr(takeUtf8(raw, pos, 4), invalidSyntax, "invalid UTF-8")
assert pos == 0

pos = 3
expectErr(takeUtf8(raw, pos, 1), invalidSyntax, "invalid UTF-8")
assert pos == 3

# 5. Borrowed document indexing for both TextSpan and ByteSpan on the same byte slice.
type Pair = object
  text: TextSpan
  bin: ByteSpan

pos = 0
try:
  let t = takeUtf8(raw, pos, 3)
  let b = takeBytes(raw, pos, 1)
  let doc = borrowed(raw, Pair(text: t, bin: b))
  assert doc[doc.value.text] == ['h', 'i', '!']
  assert doc[doc.value.bin] == [0xff'u8]
except SerdeFailure as e:
  panic diagnostic(e).message
