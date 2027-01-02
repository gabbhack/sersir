import sersir, sersir/binary, std/assertions

let policy = DecodeLimits(maxItems: 0, maxBinaryBytes: 11)
assert policy.maxDepth == 128 and policy.maxItems == 0
assert policy.maxTotalItems == high(int) and policy.maxStringBytes == high(int)
assert policy.maxInputBytes == high(int) and policy.maxBinaryBytes == 11
try: policy.checkLimits()
except SerdeFailure: assert false

for invalid in [DecodeLimits(maxDepth: -1), DecodeLimits(maxItems: -1),
    DecodeLimits(maxTotalItems: -1), DecodeLimits(maxInputBytes: -1),
    DecodeLimits(maxStringBytes: -1), DecodeLimits(maxBinaryBytes: -1)]:
  try:
    invalid.checkLimits()
    assert false
  except SerdeFailure as failure:
    assert diagnostic(failure).kind == invalidValue

let input = [0'u8, 0xc3, 0xa9]
let text = input.chars
assert text.len == input.len and cast[uint](addr text[1]) == cast[uint](addr input[1])
assert input.toOpenArray(0, -1).chars.len == 0

let untrusted = UntrustedDecodeLimits
assert untrusted.maxDepth == 32 and untrusted.maxItems == 4096
assert untrusted.maxTotalItems == 16_384 and untrusted.maxStringBytes == 65_536
assert untrusted.maxBinaryBytes == 262_144 and untrusted.maxInputBytes == 1_048_576
try: untrusted.checkLimits()
except SerdeFailure: assert false
assert DefaultDecodeLimits.maxDepth == 128 and DefaultDecodeLimits.maxItems == high(int)
assert DefaultDecodeLimits.maxTotalItems == high(int) and DefaultDecodeLimits.maxStringBytes == high(int)
assert DefaultDecodeLimits.maxBinaryBytes == high(int) and DefaultDecodeLimits.maxInputBytes == high(int)
