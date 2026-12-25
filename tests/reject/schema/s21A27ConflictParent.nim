# id: s21A27ConflictParent
# mode: check
# category: schema
# expect: sersir: duplicate write name: postal_code (first field: Host.postal_code; conflicting field: Host.address.postalCode)
import sersir, named, flattenowner
type Host {.serde.} = object
  postal_code: string
  address {.flatten.}: Address
var r = script(@[], @[])
discard decode(r, Host)
