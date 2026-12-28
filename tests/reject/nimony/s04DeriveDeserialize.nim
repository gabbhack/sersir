# id: s04DeriveDeserialize
# mode: check
# category: nimony
# expect: undeclared identifier: 'deriveDeserialize'
import sersir
type A = object
  x: int
deriveDeserialize(A)
