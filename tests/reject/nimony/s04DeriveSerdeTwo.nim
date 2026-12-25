# id: s04DeriveSerdeTwo
# mode: check
# category: nimony
# expect: undeclared identifier: 'deriveSerde'
import sersir
type
  A = object
    x: int
  B = object
    y: int
deriveSerde(A, B)
