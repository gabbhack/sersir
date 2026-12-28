## Saturating constructor-cost estimator for variant records (S11 / A84).
## Computes exact counts below the budget and saturates without integer overflow.

const DefaultConstructorLimit* = 4096

type
  ChoiceSpec* = object
    parentGate*: int
    armGates*: seq[int]
    armLabels*: seq[int]

  RecordSpec* = object
    name*: string
    choices*: seq[ChoiceSpec]
    children*: seq[RecordSpec]

  CostEstimate* = object
    row*: int
    parts*: int
    total*: int
    limit*: int
    saturated*: bool
    exceeds*: bool

func satAdd(a, b, limit: uint): uint =
  if a >= limit or b >= limit - a: limit
  else: a + b

func satMul(a, b, limit: uint): uint =
  if a == 0 or b == 0: 0'u
  elif a >= limit or b >= limit or a > limit div b: limit
  else: a * b

func satAdd*(a, b, limit: int): int {.requires: a >= 0 and b >= 0 and limit >= 0.} =
  int(satAdd(uint(a), uint(b), uint(limit)))

func satMul*(a, b, limit: int): int {.requires: a >= 0 and b >= 0 and limit >= 0.} =
  int(satMul(uint(a), uint(b), uint(limit)))

# The sentinel must be strictly larger than the budget even at high(int).
func estimateGate(choices: openArray[ChoiceSpec]; gate: int; sentinel: uint): uint =
  result = 1
  for choice in choices:
    if choice.parentGate != gate: continue
    var branchSum = 0'u
    for i in 0 ..< choice.armLabels.len:
      let labels = choice.armLabels[i]
      if labels <= 0: continue
      let childCost =
        if i < choice.armGates.len and choice.armGates[i] > 0:
          estimateGate(choices, choice.armGates[i], sentinel)
        else: 1'u
      branchSum = satAdd(branchSum, satMul(uint(labels), childCost, sentinel), sentinel)
    result = satMul(result, branchSum, sentinel)

func narrow(count: uint): int = int(min(count, uint(high(int))))

func estimateChoices*(choices: openArray[ChoiceSpec]; limit = DefaultConstructorLimit): CostEstimate
    {.requires: limit >= 0.} =
  let row = estimateGate(choices, 0, uint(limit) + 1'u)
  let over = row > uint(limit)
  CostEstimate(row: narrow(row), parts: 0, total: narrow(row), limit: limit, saturated: over, exceeds: over)

func estimateRecord*(spec: RecordSpec; limit = DefaultConstructorLimit): CostEstimate {.requires: limit >= 0.} =
  ## Independent children contribute additively, never as a Cartesian product.
  let sentinel = uint(limit) + 1'u
  let row = estimateGate(spec.choices, 0, sentinel)
  var parts = 0'u
  for child in spec.children:
    let sub = estimateRecord(child, limit)
    parts = if sub.exceeds: sentinel else: satAdd(parts, uint(sub.total), sentinel)
  let total = satAdd(row, parts, sentinel)
  let over = total > uint(limit)
  CostEstimate(row: narrow(row), parts: narrow(parts), total: narrow(total), limit: limit, saturated: over, exceeds: over)

func makeBoolChoices*(count: int; branches = 2): seq[ChoiceSpec] =
  result = @[]
  var labels: seq[int] = @[]
  var gates: seq[int] = @[]
  for i in 0 ..< branches:
    labels.add 1
    gates.add 0
  for i in 0 ..< count:
    result.add ChoiceSpec(parentGate: 0, armGates: gates, armLabels: labels)

func estimateMixed*(rootChoices, childParts: int; branches = 2; limit = DefaultConstructorLimit): CostEstimate =
  var children: seq[RecordSpec] = @[]
  for i in 0 ..< childParts:
    children.add RecordSpec(name: "Part" & $i, choices: makeBoolChoices(1, branches))
  let root = RecordSpec(name: "Row", choices: makeBoolChoices(rootChoices, branches), children: children)
  estimateRecord(root, limit)
