## Optional adapter fast path for a fixed schema. Never store a borrowed key.
import sersir/protocol

func compare(key: openArray[char]; name: string): int =
  for i in 0 ..< min(key.len, name.len):
    let diff = ord(key[i]) - ord(name[i])
    if diff != 0: return diff
  result = key.len - name.len

func matchField*(key: openArray[char]; names: openArray[string]): FieldKey =
  ## `names` is a strictly byte-sorted, compile-time list, including aliases.
  ## The index names the spelling, not the destination slot. Unknown keys
  ## must survive the next read (diagnostics and onUnknownKeys).
  var first = 0
  var last = names.len
  while first < last:
    let mid = first + (last - first) div 2
    let cmp = compare(key, names[mid])
    if cmp == 0: return ByIndex(index: mid)
    if cmp < 0: last = mid
    else: first = mid + 1
  var name = ""
  name.add key
  result = ByName(name: move(name))
