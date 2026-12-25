# id: s06AliasHitsCanonical
# mode: check
# category: schema
# expect: sersir: duplicate read name: user_id (first field: Row.userId; conflicting field: Row.other) [s06AliasHitsCanonical.nim(7, 3) vs s06AliasHitsCanonical.nim(8, 3)]
import sersir, named
type Row {.serde(renameAll(SnakeCase)).} = object
  userId: int
  other {.aliases("user_id").}: int
var r = script(@[], @[])
discard decode(r, Row)
