# Inspect *.s.nif after `nimony check`: each `pragmas` list should contain
# both symbols in source order. On e5cbbd77 only the fields keep both.
template first() {.pragma.}
template second() {.pragma.}
type
  A* {.first, second.} = object
    x* {.first, second.}: int
  B* {.second, first.} = object
    x* {.second, first.}: int
