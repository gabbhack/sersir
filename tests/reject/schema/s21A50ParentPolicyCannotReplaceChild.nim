# id: s21A50ParentPolicyCannotReplaceChild
# mode: check
# category: schema
# expect: sersir: private field Host.part.secret (owner MissingPrivatePolicy) on public boundary requires an explicit owner policy
import sersir, named, flattenowner
type Host* {.serde(skipPrivate).} = object
  part* {.flatten.}: MissingPrivatePolicy
var r = script(@[], @[])
discard decode(r, Host)
