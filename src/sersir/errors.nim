## A codec stops at the first error. Catch `SerdeFailure` at a message
## boundary, then use `diagnostic(failure).kind` for control flow. Do not
## parse the wording of a message. Propagate nested errors unchanged.
##
## ```nim
## import sersir, std/assertions
##
## proc checkId() {.raises: SerdeFailure.} =
##   atPath("a/b"):
##     atPath("~id"): reject(invalidValue, "expected a positive ID")
##
## try:
##   checkId()
##   panic "expected a failed check"
## except SerdeFailure as failure:
##   let e = diagnostic(failure)
##   assert e.kind == invalidValue and e.path == "/a~1b/~0id"
## ```
{.feature: "staticContracts".}
type
  ErrorKind* = ## Classify a failure independently of its message.
    ##
    ## - `invalidSyntax`: malformed framing or truncated input.
    ## - `wrongType`: a valid value of the wrong wire type.
    ## - `outOfRange`: numeric overflow or an exceeded budget.
    ## - `invalidValue`: a value or combination the model rejects.
    ## - `missingField`, `duplicateField`, `unknownField`: record key errors.
    ## - `trailingData`: extra input after a complete message.
    ## - `unsupportedValue`: an unavailable adapter capability.
    ## - `ioFailure`: the underlying transport failed.
    enum
      invalidSyntax, wrongType, outOfRange, invalidValue, missingField,
      duplicateField, unknownField, trailingData, unsupportedValue, ioFailure

  SerdeError* = ## Owned kind, message and RFC 6901 path. The root is `""`.
    ## For example, `/users/2/name` points to the third user's name.
    object
      kind*: ErrorKind
      path*, message*: string

  SerdeFailure* = ## Raised during traversal. Discard the failed reader or writer.
    ref object of Exception
      kind: ErrorKind
      path: string

func reject*(kind: ErrorKind; message: string) {.raises: SerdeFailure, noreturn.} =
  ## Start a new failure with a nonempty message.
  ## The enclosing field or element adds its own path. Do not replace an
  ## existing nested failure.
  raise SerdeFailure(kind: kind, msg: message)

func diagnostic*(e: nil SerdeFailure): SerdeError =
  ## Return an owned diagnostic that outlives the exception.
  # With a recoverable heap cap, even creating the exception can fail.
  # Nimony then enters the handler without an exception object.
  if e == nil: return SerdeError(kind: outOfRange, message: "out of memory")
  SerdeError(kind: e.kind, path: e.path, message: e.msg)

func segment(name: string): string =
  result = "/"
  for c in name:
    case c
    of '~': result.add "~0"
    of '/': result.add "~1"
    else: result.add c

proc prepend(e: nil SerdeFailure; name: string) {.inline.} =
  if e == nil: return
  # Keep concatenation out of the caller's overload set.
  e.path = segment(name) & e.path

template atPath*(name: string; body: void) =
  ## On failure, prepend one unescaped field name or index to the path.
  ## Escape `~` as `~0` and `/` as `~1`. Evaluate `name` only on failure.
  try:
    body
  except SerdeFailure as e:
    prepend(e, name)
    raise e
