## Shared by the compiler plugin and sersir/keys. A plan is [seed, slots...]
## with a power-of-two number of slots. A one-element plan requests fallback.
{.feature: "staticContracts".}
func bucket*(key: openArray[char]; seed, mask: int): int {.inline.} =
  ## Pick a candidate bucket for one spelling.
  # Sample a bounded number of bytes, even for arbitrarily long unknown
  # keys. Mask each step so a large length or non-ASCII byte cannot overflow.
  var x = key.len and mask
  if seed != 0 and key.len != 0:
    x = (x * seed + ord(key[0])) and mask
    # For three and four bytes the penultimate byte is already the middle.
    let mid = key.len shr 1
    if key.len > 4 and mid >= 0 and mid < key.len - 1:
      x = (x * seed + ord(key[mid])) and mask
      if key.len > 6:
        x = (x * seed + ord(key[2])) and mask
        x = (x * seed + ord(key[mid + 1])) and mask
    if key.len > 1: x = (x * seed + ord(key[key.len - 2])) and mask
    x = (x * seed + ord(key[key.len - 1])) and mask
  result = x

when defined(nimonyPlugin):
  func makePlan*(names: openArray[string]): seq[int] =
    ## Build a collision-free lookup table or request fallback.
    # Bound code size and plugin time. Never use an imperfect table: even
    # one colliding pair sends the whole layout to the ordinary matcher.
    result = @[-1]
    if names.len > 512: return
    var size = 2
    while size < names.len: size *= 2
    var table = newSeq[int](size + 1)
    while size <= names.len * 4:
      table.setLen(size + 1)
      if table.len == 0: return
      # Try length alone, then odd multipliers, then even ones before growing.
      let limit = min(size, 64)
      var seed = 0
      while seed < limit:
        for i in 1 ..< table.len: table[i] = -1
        table[0] = seed
        var perfect = true
        for i, key in names:
          let slot = 1 + bucket(key, seed, size - 1)
          if slot <= 0 or slot >= table.len or table[slot] >= 0:
            perfect = false
            break
          table[slot] = i
        if perfect: return table
        if seed == 0: seed = 1
        elif seed == limit - 1: seed = 2
        else: seed += 2
      size *= 2
