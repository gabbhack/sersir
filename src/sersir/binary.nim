## Import `sersir/binary` in byte-oriented adapters to resolve text without
## copying. The source must stay alive and unchanged for the whole borrow.
{.feature: "staticContracts".}
import std/unicode
import sersir/[borrow, errors]

when sizeof(char) != 1 or sizeof(byte) != 1:
  {.error: "binary text views require one-byte chars and bytes".}

func chars*(data: openArray[byte]): openArray[char] {.readonlyView, establishesBorrow.} =
  ## View the same bytes as characters. This does not validate UTF-8.
  # Nimony has no byte -> char slice conversion. Both elements are one byte;
  # borrow exactly the original range, never take the address of an empty view.
  if data.len == 0: return "".toOpenArray()
  result = toOpenArray(cast[ptr UncheckedArray[char]](addr data[0]), 0, data.len-1)

proc `[]`*[T](doc: Borrowed[T, byte]; text: TextSpan): openArray[char] {.readonlyView.} =
  ## TextSpan is relative to the same input as a binary ByteSpan.
  result = doc.source.chars.slice(text)

func takeBytes*(input: openArray[byte]; pos: var int; count: int): ByteSpan {.raises: SerdeFailure.} =
  ## Check one byte payload range and advance past it only on success.
  ## Decode and bound the length in the format reader before calling this.
  result = span(input, pos, count)
  pos += count

proc takeUtf8*(input: openArray[byte]; pos: var int; count: int): TextSpan {.raises: SerdeFailure.} =
  ## Check one UTF-8 payload and advance past it only on success.
  ## Decode and bound the length in the format reader before calling this.
  let text = input.chars
  result = span(text, pos, count)
  if validateUtf8(text.slice(result)) != -1: reject(invalidSyntax, "invalid UTF-8")
  pos += count
