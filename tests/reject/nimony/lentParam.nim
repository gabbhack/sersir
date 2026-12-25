# id: lentParam
# mode: check
# category: nimony
# expect: invalid type 'lent string' for a parameter
proc size(x: lent string): int = x.len
