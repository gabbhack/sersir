import sersir/errors

proc nestedFailure() {.raises: SerdeFailure.} =
  atPath("outer"):
    atPath("inner"):
      # A recoverable heap cap can leave the handler without an exception object.
      let missing: nil SerdeFailure = nil
      raise missing

try:
  nestedFailure()
  panic "expected SerdeFailure"
except SerdeFailure as failure:
  let e = diagnostic(failure)
  if e.kind != outOfRange or e.path != "" or e.message != "out of memory":
    panic "lost allocation failure"
