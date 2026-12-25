# id: requiresInit
# mode: check
# category: nimony
# expect: expected pragma
type Packet {.requiresInit.} = object
  id: int
