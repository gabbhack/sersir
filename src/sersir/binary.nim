## Resolve borrowed text in byte-oriented formats without copying.
import sersir/borrow

func chars*(data: openArray[byte]): openArray[char] {.readonlyView, establishesBorrow.} =
  # Nimony has no byte -> char slice conversion. Both elements are one byte;
  # borrow exactly the original range, never take the address of an empty view.
  if data.len == 0: return "".toOpenArray()
  result = toOpenArray(cast[ptr UncheckedArray[char]](addr data[0]), 0, data.len-1)

proc `[]`*[T](doc: Borrowed[T, byte]; text: TextSpan): openArray[char] {.readonlyView.} =
  ## TextSpan is relative to the same input as a binary ByteSpan.
  result = doc.source.chars.slice(text)
