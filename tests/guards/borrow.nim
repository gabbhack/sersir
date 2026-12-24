import sersir/binary

when defined(leak):
  proc make(): openArray[char] =
    let tmp = @[120'u8]
    result = tmp.chars
  discard make()
else:
  var x = @[1'u8]
  let t = x.chars
  when defined(mutate): x[0] = 2
  if t[0] != '\x01': panic "bad view"
