# id: s21A26ClosedAliasNoFlattenable
# mode: check
# category: schema
# expect: sersir: cannot flatten ClosedChild at Host.child; mark ClosedChild with flattenable
import sersir, named, flattenowner
type Host {.serde.} = object
  child {.flatten.}: ClosedAlias
var r = script(@[], @[])
discard decode(r, Host)
