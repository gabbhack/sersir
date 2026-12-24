## Shared by the compiler plugin and sersir/keys. A plan is [seed, slots...]
## with a power-of-two number of slots. A one-element plan requests fallback.
{.feature: "staticContracts".}
func bucket*(key: openArray[char]; seed, mask: int): int {.inline.} =
  ## Pick a candidate bucket for one spelling.
  # Prefer length alone. Otherwise mix in a prefix and two suffix bytes;
  # bounded work even for arbitrarily long unknown keys. Mask intermediates
  # so neither a large length nor a byte outside ASCII can overflow int.
  var x = key.len and mask
  if seed != 0 and key.len != 0:
    x = (x * seed + ord(key[0])) and mask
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
      for seed in 0 ..< min(size, 64):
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
      size *= 2
