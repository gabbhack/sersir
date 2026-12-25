# id: s04DeriveSerialize
# mode: check
# category: nimony
# expect: undeclared identifier: 'deriveSerialize'
import sersir
type A = object
  x: int
deriveSerialize(A)
