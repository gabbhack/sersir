## Bit-preserving IEEE 754 interchange only. No pointers, alignment or
## endianness assumptions here: each format assembles its own integer.
{.feature: "staticContracts".}
when sizeof(float32) != sizeof(uint32) or sizeof(float64) != sizeof(uint64):
  {.error: "unsupported float width".}

func floatBits*(x: float32): uint32 {.inline.} = cast[uint32](x)
func floatBits*(x: float64): uint64 {.inline.} = cast[uint64](x)
func fromBits*(x: uint32): float32 {.inline.} = cast[float32](x)
func fromBits*(x: uint64): float64 {.inline.} = cast[float64](x)
