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

func satAdd*(a, b, limit: int): int =
  if a >= limit or b >= limit - a: limit
  else: a + b

func satMul*(a, b, limit: int): int =
  if a == 0 or b == 0: 0
  elif a >= limit or b >= limit or a > limit div b: limit
  else: a * b

func estimateGate(choices: openArray[ChoiceSpec]; gate, sentinel: int): int =
  result = 1
  for choice in choices:
    if choice.parentGate != gate: continue
    var branchSum = 0
    for i in 0 ..< choice.armLabels.len:
      let labels = choice.armLabels[i]
      let childCost =
        if i < choice.armGates.len and choice.armGates[i] > 0:
          estimateGate(choices, choice.armGates[i], sentinel)
        else: 1
      branchSum = satAdd(branchSum, satMul(labels, childCost, sentinel), sentinel)
    result = satMul(result, branchSum, sentinel)

func estimateChoices*(choices: openArray[ChoiceSpec]; limit = DefaultConstructorLimit): CostEstimate =
  let sentinel = if limit < high(int): limit + 1 else: high(int)
  let row = estimateGate(choices, 0, sentinel)
  let over = row > limit
  CostEstimate(row: row, parts: 0, total: row, limit: limit, saturated: over, exceeds: over)

func estimateRecord*(spec: RecordSpec; limit = DefaultConstructorLimit): CostEstimate =
  ## Independent children contribute additively, never as a Cartesian product.
  let sentinel = if limit < high(int): limit + 1 else: high(int)
  let row = estimateGate(spec.choices, 0, sentinel)
  var parts = 0
  var over = row > limit
  for child in spec.children:
    let sub = estimateRecord(child, limit)
    if sub.exceeds: over = true
    parts = satAdd(parts, sub.total, sentinel)
  let total = satAdd(row, parts, sentinel)
  if parts > limit or total > limit: over = true
  CostEstimate(row: row, parts: parts, total: total, limit: limit, saturated: over, exceeds: over)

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
