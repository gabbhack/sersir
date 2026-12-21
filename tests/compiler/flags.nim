## Remove * from supports to reproduce the unsatisfied concept in client.nim.
proc supports*(x: int): bool = true
type Supported = concept
  proc supports(x: Self): bool
proc accept*[T: Supported](x: T): bool = true
