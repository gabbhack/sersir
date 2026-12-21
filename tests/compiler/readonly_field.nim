# Expected: neither binding allows a write through a read-only view.
type Box = object
  data: openArray[char]

func view(s: string): Box {.readonlyView.} =
  Box(data: s.toOpenArray())

proc write(s: string) =
  let box = view(s)
  when defined(control):
    var alias = box
    alias.data[0] = 'X'
  else:
    var alias = box.data
    alias[0] = 'X'
