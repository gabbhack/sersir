# id: selfTransparentRead
# mode: check
# category: schema
# expect: sersir: conflicting node strategies on Id.n: transparent participant cannot also use with or via
import sersir, packed
type Id {.deserialize(transparent).} = object
  n {.via(Id).}: int
var d = reader([1'u8])
discard decode(d, Id)
