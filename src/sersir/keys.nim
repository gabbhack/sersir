## Optional fast path for named readers. Implement `nextMatchedField(index,
## names, expected, plan, canSkip): MatchedField` alongside `nextField`.
## Pass `names` and `plan` unmodified to `matchKey`; the hashing algorithm stays
## internal to Sersir. A hint is never proof of a match. A reader can
## use it for an exact match on a nonempty ASCII key accepted by `canHint`.
## Otherwise fall back to ordinary decoding without consuming input. Only return
## `MatchSkipped()` after consuming one unknown value (with its path and
## budgets) when `canSkip` is true. `MatchUnknown` owns its diagnostic string.
{.feature: "staticContracts".}
import sersir/[protocol, keyplan]

const
  EmptyNames* = default(array[0, string])
  EmptyPlan* = [KeyPlanEntry(-1)]

func canHint*(key: string): bool {.inline.} =
  ## A fast-path key uses only ASCII letters, digits, dot, dash or underscore.
  if key.len == 0: return false
  for ch in key:
    if ch notin {'a'..'z', 'A'..'Z', '0'..'9', '_', '-', '.'}: return false
  result = true

func spellingHint*(offset: int): SpellingHint {.inline.} =
  ## Decode one entry from a packed compile-time hint table.
  if offset < 0: return SpellingHint(found: false)
  result = SpellingHint(found: true, id: SpellingId(offset))

func checkedSpelling*(id: SpellingId; count: int): int {.inline, raises: SerdeFailure, ensures: result >= 0 and result < count.} =
  ## Validate adapter output before indexing any generated table.
  let index = int(id)
  if index < 0 or index >= count: reject(invalidValue, "invalid schema key index")
  result = index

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
    if mid < 0 or mid >= names.len: break
    let cmp = compare(key, names[mid])
    if cmp == 0: return spellingHint(mid)
    if cmp < 0: last = mid
    else: first = mid + 1
  result = SpellingHint(found: false)

func matches(key: openArray[char]; name: string): bool {.inline.} =
  key == name.toOpenArray()

func matchKey*(key: openArray[char]; names: openArray[string]; plan: openArray[KeyPlanEntry]): SpellingHint =
  ## Match a decoded key slice against the byte-sorted `names` using the opaque
  ## compile-time `plan`. A hash hit is always verified against the full spelling.
  if names.len == 0: return SpellingHint(found: false)
  when not defined(sersirNoKeyHash):
    if plan.len > 1:
      let slot = 1 + bucket(key, int(plan[0]), plan.len - 2)
      if slot <= 0 or slot >= plan.len: return SpellingHint(found: false)
      let i = int(plan[slot])
      if i >= 0 and i < names.len and matches(key, names[i]): return spellingHint(i)
      return SpellingHint(found: false)
  if names.len <= 8:
    for i in 0 ..< names.len:
      if matches(key, names[i]): return spellingHint(i)
  else: return binarySearch(key, names)
  result = SpellingHint(found: false)

func matchField*(key: openArray[char]; names: openArray[string];
    plan: openArray[KeyPlanEntry] = EmptyPlan): MatchedField =
  ## Match a decoded key without early skipping. `MatchHit` carries a spelling
  ## ID; `MatchUnknown` owns the unknown key string. No slice escapes the call.
  let i = matchKey(key, names, plan)
  if i.found: return MatchHit(spelling: i.id)
  var name = ""
  name.add key
  result = MatchUnknown(name: ensureMove(name))

func position*(id: RecordPosition): int {.inline.} =
  ## Convert only at the positional dispatch boundary, before range checking.
  int(id)
