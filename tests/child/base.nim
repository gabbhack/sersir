import sersir
import ../parent/base as parent
func hide*(v: int): bool = v == 1
type Child* {.serde.} = object of parent.Base
  y* {.skipSerializeIf(hide).}: int
