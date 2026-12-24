import sersir/layout
proc test() =
  let original = filled(42)
  let second = original
  if not present(original): panic "unexpected empty slot"
  if not present(second): panic "unexpected empty copy"
test()
