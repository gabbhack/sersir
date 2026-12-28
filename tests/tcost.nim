## Unit tests for S11 saturating constructor-cost estimator (A28, A84).
import std/assertions
import sersir/plugin/cost

# Five mixed models from §15: 10+0, 9+1, 8+2, 5+5, 0+10.
block mixedModels:
  let m10 = estimateMixed(10, 0)
  assert m10.row == 1024 and m10.parts == 0 and m10.total == 1024 and not m10.exceeds

  let m9 = estimateMixed(9, 1)
  assert m9.row == 512 and m9.parts == 2 and m9.total == 514 and not m9.exceeds

  let m8 = estimateMixed(8, 2)
  assert m8.row == 256 and m8.parts == 4 and m8.total == 260 and not m8.exceeds

  let m5 = estimateMixed(5, 5)
  assert m5.row == 32 and m5.parts == 10 and m5.total == 42 and not m5.exceeds

  let m0 = estimateMixed(0, 10)
  assert m0.row == 1 and m0.parts == 20 and m0.total == 21 and not m0.exceeds

# A84 Scenario 1: indivisible object with many independent selectors saturates
# cleanly without integer overflow.
block indivisibleSaturation:
  for n in [13, 20, 64, 100, 1000]:
    let est = estimateMixed(n, 0)
    assert est.saturated and est.exceeds
    assert est.row == DefaultConstructorLimit + 1
    assert est.parts == 0
    assert est.total == DefaultConstructorLimit + 1

# A84 Scenario 2: same selector count split across independent children does
# NOT multiply across children.
block independentChildrenLinear:
  let c64 = estimateMixed(0, 64)
  assert not c64.saturated and not c64.exceeds
  assert c64.row == 1 and c64.parts == 128 and c64.total == 129

  let c100 = estimateMixed(0, 100)
  assert not c100.saturated and not c100.exceeds
  assert c100.row == 1 and c100.parts == 200 and c100.total == 201

  let c1000 = estimateMixed(0, 1000)
  assert not c1000.saturated and not c1000.exceeds
  assert c1000.row == 1 and c1000.parts == 2000 and c1000.total == 2001

# Nested choice inside one arm only multiplies that arm, not unrelated arms.
block nestedChoice:
  let choices = @[
    ChoiceSpec(parentGate: 0, armGates: @[1, 2], armLabels: @[1, 1]),
    ChoiceSpec(parentGate: 1, armGates: @[3, 4, 5], armLabels: @[1, 1, 1]),
  ]
  let est = estimateChoices(choices)
  assert est.row == 4 and est.total == 4 and not est.exceeds

# Overflow-safe arithmetic at extreme limits.
block extremeLimits:
  var top = high(int)
  assert satMul(top, top, top) == top
  assert satAdd(top, 1, top) == top
  assert satAdd(top - 5, 10, top) == top
  assert satMul(0, top, 10) == 0
  let exact = @[ChoiceSpec(armLabels: @[top])]
  let fits = estimateChoices(exact, top)
  assert fits.total == top and not fits.saturated and not fits.exceeds
  let huge = estimateChoices(makeBoolChoices(100), top)
  assert huge.total == top and huge.exceeds and huge.saturated
  let sum = estimateRecord(RecordSpec(children: @[RecordSpec(choices: exact)]), top)
  assert sum.row == 1 and sum.parts == top and sum.total == top and sum.exceeds and sum.saturated
  let empty = estimateChoices(@[], 0)
  assert empty.total == 1 and empty.exceeds and empty.saturated
