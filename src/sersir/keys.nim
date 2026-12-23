## Optional fast path for named readers. Implement `nextKnownField` to
## consume one key and its separator and match the decoded key before moving
## the cursor. Return `NoField()` at the end of the record.
## Alternatively implement `nextPlannedField(index, names, expected, plan,
## canSkip, unknown)` returning a nonnegative spelling index or a `Plan*`
## result. Treat `expected` only as a candidate. Use `plannedIndex` for
## arbitrary decoded keys. Return `PlanSkipped` only if `canSkip` is true,
## after validating the unknown value and accounting for its error path.
import sersir/[protocol, keyplan]

const
  PlanEnd* = -1
    ## The reader is at the record terminator, as for NoField().
  PlanUnknown* = -2
    ## The reader supplied an owned unknown spelling; the value is unread.
  PlanSkipped* = -3
    ## The reader consumed an unknown value with its own path and budgets.

func compare(key: openArray[char]; name: string): int =
  for i in 0 ..< min(key.len, name.len):
    let diff = ord(key[i]) - ord(name[i])
    if diff != 0: return diff
  result = key.len - name.len

func binarySearch(key: openArray[char]; names: openArray[string]): int =
  var first = 0
  var last = names.len
  while first < last:
    let mid = first + (last - first) div 2
    let cmp = compare(key, names[mid])
    if cmp == 0: return mid
    if cmp < 0: last = mid
    else: first = mid + 1
  result = -1

func matches(key: openArray[char]; name: string): bool {.inline.} =
  key.len == name.len and (key.len == 0 or cmpMem(addr key[0], readRawData(name), key.len) == 0)

func plannedIndex*(key: openArray[char]; names: openArray[string]; plan: openArray[int]): int =
  ## Return a spelling index or -1. Pass the unmodified names and lookup
  ## table from nextPlannedField. A hash hit is only a candidate, even for
  ## a perfect table: unknown spellings can land in any bucket.
  if plan.len > 1:
    let i = plan[1 + bucket(key, plan[0], plan.len - 2)]
    if i >= 0 and i < names.len and matches(key, names[i]): return i
  elif names.len <= 8:
    for i in 0 ..< names.len:
      if matches(key, names[i]): return i
  else: return binarySearch(key, names)
  result = -1

func matchField*(key: openArray[char]; names: openArray[string]): FieldKey =
  ## Search a byte-sorted, unique list of accepted names including aliases.
  ## `ByIndex` is the spelling index, not the field ordinal. `ByName` owns an
  ## unknown spelling for diagnostics and hooks. No slice escapes the call.
  let i = binarySearch(key, names)
  if i >= 0: return ByIndex(index: i)
  var name = ""
  name.add key
  result = ByName(name: move(name))
