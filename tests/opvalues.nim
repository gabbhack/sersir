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

type
  Operators* {.serde.} = object
    infix* {.defaultValue: 1 + 2.}: int
    quoted* {.defaultValue: `+`(1, 2).}: int
    prefix* {.defaultValue: -v.}: int
  RegisteredOps* = object
    product* {.defaultValue: 3 * 4.}: int
    maximum* {.defaultValue: max(3, 4).}: int

deriveSerde(RegisteredOps)
