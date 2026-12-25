import sersir
func hide*(v: int): bool = v == 0
type Base* {.serialize.} = object of RootObj
  x* {.skipSerializeIf(hide).}: int
