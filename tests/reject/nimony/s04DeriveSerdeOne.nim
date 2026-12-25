# id: s04DeriveSerdeOne
# mode: check
# category: nimony
# expect: undeclared identifier: 'deriveSerde'
import sersir
type A = object
  x: int
deriveSerde(A)
