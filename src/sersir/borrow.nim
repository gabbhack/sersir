## One checked borrow per document. Fields store positions, never pointers.
import std/result
import sersir/core

type
  Span*[E] = object
    ## Input-relative element range. The default is empty at offset zero.
    first, count: int
  TextSpan* = Span[char]
  ByteSpan* = Span[byte]
  Borrowed*[T, E] = object
    ## Keep by value, within the lifetime of the input. Resolve spans here.
    input: openArray[E]
    value*: T

func len*[E](part: Span[E]): int = part.count

func fits*[E](part: Span[E]; size: int): bool =
  part.first >= 0 and part.count >= 0 and part.first <= size and part.count <= size - part.first

proc span*[E](input: openArray[E]; first, count: int): Span[E] {.raises: SerdeFailure.} =
  ## For adapters. Check even in builds without bounds checks.
  result = Span[E](first: first, count: count)
  if not result.fits(input.len): reject(invalidSyntax, "range outside input")

proc slice*[E](input: openArray[E]; part: Span[E]): openArray[E] {.readonlyView.} =
  ## Relative to this input. Like an index, a span carries no document identity.
  if not part.fits(input.len): panic "span outside document"
  result = input.toOpenArray(part.first, part.first + part.count - 1)

proc `[]`*[T, E](doc: Borrowed[T, E]; part: Span[E]): openArray[E] {.readonlyView.} =
  ## Index with a span from this document. Crossing documents is a caller error.
  result = doc.input.slice(part)

func source*[T, E](doc: Borrowed[T, E]): openArray[E] {.readonlyView.} = doc.input

proc decodeBorrowed*[E; D: Decoder; T: Deserializable[D]](
    input: openArray[E]; d: var D; t: typedesc[T]): Result[Borrowed[T, E], SerdeError] =
  ## `d` must read this exact input. Only the immutable first parameter escapes.
  try:
    let value = deserialize(d, T)
    d.finishRead()
    result = ok[Borrowed[T, E], SerdeError](Borrowed[T, E](input: input, value: value))
  except SerdeFailure as e:
    # 0.6.5 treats err(diagnostic(e)) as a borrow of a temporary.
    let info = diagnostic(e)
    result = err[Borrowed[T, E], SerdeError](
      SerdeError(kind: info.kind, path: info.path, message: info.message))

proc deserialize*[D: Deserializer](d: var D; t: typedesc[TextSpan]): TextSpan {.untyped, raises: SerdeFailure.} =
  when compiles(d.readTextSpan()): result = d.readTextSpan()
  else: reject(unsupportedValue, "format cannot lend text")

proc deserialize*[D: Deserializer](d: var D; t: typedesc[ByteSpan]): ByteSpan {.untyped, raises: SerdeFailure.} =
  when compiles(d.readByteSpan()): result = d.readByteSpan()
  else: reject(unsupportedValue, "format cannot lend bytes")
