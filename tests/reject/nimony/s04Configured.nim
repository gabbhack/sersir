# id: s04Configured
# mode: check
# category: nimony
# expect: undeclared identifier: 'configured'
import sersir
type A = object
  x: int
discard configured(A)
