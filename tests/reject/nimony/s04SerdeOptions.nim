# id: s04SerdeOptions
# mode: check
# category: nimony
# expect: expected pragma
import sersir
type A {.serdeOptions(skipPrivate).} = object
  x: int
