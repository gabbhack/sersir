## Deterministic byte inputs shared by the core and adapter suites.
import std/random

iterator mutations*(valid: seq[byte]): seq[byte] {.sideEffect.} =
  ## Exercise every truncated prefix, single-bit changes, permutations and random bytes.
  var rng = initRand(4096)
  for n in 0 ..< valid.len:
    yield valid[0 ..< n]
    var changed = valid
    changed[n] = changed[n] xor byte(1 shl rng.rand(7))
    yield changed
  for i in 0 ..< 128:
    var shuffled = valid
    rng.shuffle(shuffled)
    yield shuffled
    var noise = newSeq[byte](rng.rand(64))
    for j in 0 ..< noise.len: noise[j] = byte(rng.rand(255))
    yield noise
