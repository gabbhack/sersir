# id: s21A26AliasCannotGrant
# mode: check
# category: schema
# expect: sersir: cannot flatten ClosedChild at Host.child; mark ClosedChild with flattenable
import sersir, named, flattenowner
type
  Alias {.flattenable.} = ClosedChild
  Host {.serde.} = object
    child {.flatten.}: Alias
var r = script(@[], @[])
discard decode(r, Host)
