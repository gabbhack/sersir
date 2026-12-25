## Proc values must not enter the overload set for a built-in operator.
{.feature: "assumeSync".} # Single-threaded proc-variable fixture.
import sersir

func compute(x, y: int): int = 78
func flip(x: int): int = 49
let `+`* = compute
let `-`* = flip
var `*`*: proc(x, y: int): int {.nimcall, noSideEffect.} = compute
const v* = 1

let max* = compute

proc makeInfix*(): int = 1 + 2
proc makeQuoted*(): int = `+`(1, 2)
proc makePrefix*(): int = -v
proc makeProduct*(): int = 3 * 4
proc makeMaximum*(): int = max(3, 4)

type
  Operators* {.serde.} = object
    infix* {.defaultWith(makeInfix).}: int
    quoted* {.defaultWith(makeQuoted).}: int
    prefix* {.defaultWith(makePrefix).}: int
  RegisteredOps* = object
    product* {.defaultWith(makeProduct).}: int
    maximum* {.defaultWith(makeMaximum).}: int

deriveSerde(RegisteredOps)
