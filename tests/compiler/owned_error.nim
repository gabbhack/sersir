# Expected: Err owns its string. Neither form borrows any error storage.
import std/result

func message(): string = "empty"

proc parse(x: openArray[char]): Result[openArray[char], string] =
  if x.len > 0:
    result = ok[openArray[char], string](x)
  else:
    when defined(control):
      result = err[openArray[char], string]("empty")
    else:
      result = err[openArray[char], string](message())
