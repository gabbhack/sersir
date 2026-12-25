# id: s25A93ParentAliasCollidesChildAlias
# mode: check
# category: schema
# expect: sersir: duplicate read name: cid (first field: Bad.target.chatId; conflicting field: Bad.extra)
import sersir, named
type
  Target {.serde(flattenable, untagged, renameAll(SnakeCase)).} = object
    case
    of Common: chatId {.aliases("cid").}: int
    of Inline: inlineId: string
  Bad {.serde.} = object
    target {.flatten.}: Target
    extra {.aliases("cid").}: int
var r = script(@[], @[])
discard decode(r, Bad)
