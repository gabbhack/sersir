# Expected: expanding a template preserves string.toOpenArray's readonlyView.
template wrap(s: string): untyped = s.toOpenArray()

proc write(s: string) =
  when defined(control):
    var alias = s.toOpenArray()
    alias[0] = 'X'
  else:
    var alias = wrap(s)
    alias[0] = 'X'
