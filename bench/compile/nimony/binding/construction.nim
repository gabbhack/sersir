import std/syncio
from record import Inner, factory

when not defined(inOwner):
  template default(t: typedesc[bool]): bool = true

echo factory().flag, ":", default(Inner).flag, ":", system.default(Inner).flag, ":", Inner().flag
