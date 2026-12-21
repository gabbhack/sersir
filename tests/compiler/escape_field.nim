# Expected: both forms reject a view into a local string.
type Box = object
  data: openArray[char]

proc dangling(): openArray[char] =
  var local = "abc"
  when defined(control):
    result = local.toOpenArray()
  else:
    let box = Box(data: local.toOpenArray())
    result = box.data
