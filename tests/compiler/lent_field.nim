# Compile only: the same field becomes non-borrowable alongside a view.
type Box = object
  when not defined(control):
    input: openArray[char]
  value: string

func get(box: Box): lent string = box.value
