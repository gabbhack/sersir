# Compile only: a declaration passed through an identity template.
template declare(body: untyped) {.untyped.} = body
declare:
  type Local = object
    id: int

when defined(control):
  let value = Local(id: 1)
else:
  proc make(): Local = Local(id: 1)
