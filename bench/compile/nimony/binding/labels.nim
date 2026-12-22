template mark(expr: untyped) {.pragma.}

type Row[N: static int] = object
  a {.mark: origin.N.}: int
  b {.mark: f(N = N).}: int
  c {.mark: Point(N: N).}: int
