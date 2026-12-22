## The message boundary owns the diagnostic. Build paths only on failure.
type
  ErrorKind* = enum
    invalidSyntax, wrongType, outOfRange, invalidValue, missingField,
    duplicateField, unknownField, trailingData, unsupportedValue, ioFailure

  SerdeError* = object
    ## Owned diagnostic. `path` is an RFC 6901 pointer, "" at the root.
    kind*: ErrorKind
    path*, message*: string

  SerdeFailure* = ref object of Exception
    ## Internal propagation channel for adapters and custom codecs. Use `reject`.
    kind: ErrorKind
    path: string

proc reject*(kind: ErrorKind; message: string) {.raises: SerdeFailure, noreturn.} =
  ## Stop at the first error. The enclosing field/element adds its own path.
  raise SerdeFailure(kind: kind, msg: message)

func diagnostic*(e: SerdeFailure): SerdeError =
  ## Detach a diagnostic when calling a checked, single-value reader directly.
  SerdeError(kind: e.kind, path: e.path, message: e.msg)

func segment(name: string): string =
  result = "/"
  for c in name:
    case c
    of '~': result.add "~0"
    of '/': result.add "~1"
    else: result.add c

proc prepend(e: SerdeFailure; name: string) {.inline.} =
  # Keep concatenation out of the untyped caller's overload set.
  e.path = segment(name) & e.path

template atPath*(name, body: untyped) {.untyped.} =
  # Build the path only on failure, never on a successful traversal.
  try:
    body
  except SerdeFailure as e:
    prepend(e, name)
    raise e
