## Experimental document borrowing. Prefer owned values across asynchronous
## boundaries. A `Span` is an offset and count, not a pointer or a document
## identity. Resolve each span on the document it came from. A checked range
## cannot detect that it belongs to a different input of the same size.
##
## Use `seq[TextSpan]`, never `seq[openArray[char]]`. Nimony 0.6.5 does not
## track nested borrows behind `seq`, `ref` or `ptr`. Do not wrap read-only
## accessors in templates. A borrow does not promise zero allocations.
{.feature: "staticContracts".}
import sersir/core

type
  Span*[E] = ## Input-relative element range. The default is empty at offset zero.
    object
      first, count: int
  TextSpan* = Span[char] ## Text in the original input, not unescaped or transformed text.
  ByteSpan* = Span[byte] ## Native binary payload in the original input.
  Borrowed*[T, E] = ## Keep this document by value and its input stable and alive.
    ## Access the model through `doc.value` and resolve a span as `doc[part]`.
    object
      input: openArray[E]
      value*: T

func len*[E](part: Span[E]): int =
  ## Return the element count, not the end offset.
  part.count

func fits*[E](part: Span[E]; size: int): bool =
  ## Check bounds against an input length without accessing the input.
  part.first >= 0 and part.count >= 0 and part.first <= size and part.count <= size - part.first

func span*[E](input: openArray[E]; first, count: int): Span[E] {.raises: SerdeFailure.} =
  ## Create a range or reject with `invalidSyntax`, even without bounds checks.
  result = Span[E](first: first, count: count)
  if not result.fits(input.len): reject(invalidSyntax, "range outside input")

proc slice*[E](input: openArray[E]; part: Span[E]): openArray[E] {.readonlyView.} =
  ## Borrow the range read-only. Panics if the range is outside the input.
  if not part.fits(input.len): panic "span outside document"
  result = input.toOpenArray(part.first, part.first + part.count - 1)

proc `[]`*[T, E](doc: Borrowed[T, E]; part: Span[E]): openArray[E] {.readonlyView.} =
  ## Index with a span from this document. Crossing documents is a caller error.
  result = doc.input.slice(part)

func source*[T, E](doc: Borrowed[T, E]): openArray[E] {.readonlyView.} =
  ## Borrow the exact read-only slice used to decode this document.
  doc.input

func borrowed*[E, T](input: openArray[E]; value: sink T): Borrowed[T, E] =
  ## Tie a decoded model to the original input after validating the tail.
  Borrowed[T, E](input: input, value: ensureMove(value))

proc decodeBorrowed*[E; D: Decoder; T: Deserializable[D]](
    input: openArray[E]; d: var D; t: typedesc[T]): Borrowed[T, E] {.raises: SerdeFailure.} =
  ## Decode one complete message, validating the tail before returning.
  ## `d` must read this exact input. The document borrows only `input`,
  ## not the mutable cursor. Discard the cursor after failure.
  let value = deserialize(d, T)
  d.finishRead()
  result = Borrowed[T, E](input: input, value: ensureMove(value))

func readTextSpan[D: Deserializer](d: var D): TextSpan {.raises: SerdeFailure.} =
  reject(unsupportedValue, "format cannot lend text")

func readByteSpan[D: Deserializer](d: var D): ByteSpan {.raises: SerdeFailure.} =
  reject(unsupportedValue, "format cannot lend bytes")

proc deserialize*[D: Deserializer](d: var D; t: typedesc[TextSpan]): TextSpan {.raises: SerdeFailure.} =
  ## Read an input-relative text span. Requires adapter support for `readTextSpan`.
  result = d.readTextSpan()

proc deserialize*[D: Deserializer](d: var D; t: typedesc[ByteSpan]): ByteSpan {.raises: SerdeFailure.} =
  ## Read an input-relative binary span. Requires adapter support for `readByteSpan`.
  result = d.readByteSpan()
