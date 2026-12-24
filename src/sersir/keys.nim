## Optional fast path for named readers. Implement `nextKnownField` to
## consume one key and its separator and match the decoded key before moving
## the cursor. Return `NoField()` at the end of the record.
## Alternatively implement `nextPlannedField(index, names, expected, plan,
## canSkip): PlanMatch`. A hint is never proof of a match. Only return
## `PlanSkipped()` after consuming the value (with its path and budgets)
## when `canSkip` is true. An unknown spelling owns its diagnostic string.
import sersir/[protocol, keyplan]

type
  SpellingId* = distinct int ## Index into sorted names, not a record slot.
  SpellingHint* = object
    case found*: bool
    of true: id*: SpellingId
    else: discard
  PlanMatch* = object
    case
    of PlanEnd: discard
    of PlanSkipped: discard
    of PlanUnknown: name*: string
    of PlanHit: spelling*: SpellingId

func spellingHint*(offset: int): SpellingHint {.inline.} =
  ## Decode one entry from a packed compile-time hint table.
  if offset < 0: return SpellingHint(found: false)
  result = SpellingHint(found: true, id: SpellingId(offset))

func checkedSpelling*(id: SpellingId; count: int): int {.inline, raises: SerdeFailure.} =
  ## Validate adapter output before indexing any generated table.
  if int(id) < 0 or int(id) >= count: reject(invalidValue, "invalid schema key index")
  result = int(id)

func compare(key: openArray[char]; name: string): int =
  for i in 0 ..< min(key.len, name.len):
    let diff = ord(key[i]) - ord(name[i])
    if diff != 0: return diff
  result = key.len - name.len

func binarySearch(key: openArray[char]; names: openArray[string]): SpellingHint =
  var first = 0
  var last = names.len
  while first < last:
    let mid = first + (last - first) div 2
    let cmp = compare(key, names[mid])
    if cmp == 0: return spellingHint(mid)
    if cmp < 0: last = mid
    else: first = mid + 1
  result = SpellingHint(found: false)

func matches(key: openArray[char]; name: string): bool {.inline.} =
  key == name.toOpenArray()

func plannedIndex*(key: openArray[char]; names: openArray[string]; plan: openArray[int]): SpellingHint =
  ## Return a spelling hint. Pass the unmodified names and lookup
  ## table from nextPlannedField. A hash hit is only a candidate, even for
  ## a perfect table: unknown spellings can land in any bucket.
  if plan.len > 1:
    let i = plan[1 + bucket(key, plan[0], plan.len - 2)]
    if i >= 0 and i < names.len and matches(key, names[i]): return spellingHint(i)
  elif names.len <= 8:
    for i in 0 ..< names.len:
      if matches(key, names[i]): return spellingHint(i)
  else: return binarySearch(key, names)
  result = SpellingHint(found: false)

func matchField*(key: openArray[char]; names: openArray[string]): FieldKey =
  ## Search a byte-sorted, unique list of accepted names including aliases.
  ## `ByIndex` is the spelling index, not the field ordinal. `ByName` owns an
  ## unknown spelling for diagnostics and hooks. No slice escapes the call.
  let i = plannedIndex(key, names, [])
  if i.found: return ByIndex(index: int(i.id))
  var name = ""
  name.add key
  result = ByName(name: move(name))
