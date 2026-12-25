# id: variantExpansionLimit
# mode: check
# category: schema
# expect: sersir: variant constructor expansion exceeds limit (4096) on TooWide
import sersir, named
type TooWide {.serde.} = object
  case f0: bool
  of true: v0: int
  else: discard
  case f1: bool
  of true: v1: int
  else: discard
  case f2: bool
  of true: v2: int
  else: discard
  case f3: bool
  of true: v3: int
  else: discard
  case f4: bool
  of true: v4: int
  else: discard
  case f5: bool
  of true: v5: int
  else: discard
  case f6: bool
  of true: v6: int
  else: discard
  case f7: bool
  of true: v7: int
  else: discard
  case f8: bool
  of true: v8: int
  else: discard
  case f9: bool
  of true: v9: int
  else: discard
  case f10: bool
  of true: v10: int
  else: discard
  case f11: bool
  of true: v11: int
  else: discard
  case f12: bool
  of true: v12: int
  else: discard
var d = script(@[], @[])
discard decode(d, TooWide)
