## Optional fast path for named readers. Implement `nextKnownField` to
## consume one key and its separator and match the decoded key before moving
## the cursor. Return `NoField()` at the end of the record.
import sersir/protocol

func compare(key: openArray[char]; name: string): int =
  for i in 0 ..< min(key.len, name.len):
    let diff = ord(key[i]) - ord(name[i])
    if diff != 0: return diff
  result = key.len - name.len

func matchField*(key: openArray[char]; names: openArray[string]): FieldKey =
  ## Search a byte-sorted, unique list of accepted names including aliases.
  ## `ByIndex` is the spelling index, not the field ordinal. `ByName` owns an
  ## unknown spelling for diagnostics and hooks. No slice escapes the call.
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
