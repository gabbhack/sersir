# id: s25A93ParentFieldCollidesChildArm
# mode: check
# category: schema
# expect: sersir: duplicate write name: chat_id (first field: Bad.target.chatId; conflicting field: Bad.chat_id)
import sersir, named
type
  Target {.serde(flattenable, untagged, renameAll(SnakeCase)).} = object
    case
    of Common: chatId: int
    of Inline: inlineId: string
  Bad {.serde.} = object
    target {.flatten.}: Target
    chat_id: int
var r = script(@[], @[])
discard decode(r, Bad)
