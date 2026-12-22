# Include privately. Resolve the routine as a value before passing any
# adapter or model arguments. The template disappears; the backend gets
# a direct call to the specialization, not a proc variable. Use in deferred
# bodies for generic routines; pass callbacks themselves, never their calls.
template closed(operation: untyped): untyped {.untyped.} = operation
