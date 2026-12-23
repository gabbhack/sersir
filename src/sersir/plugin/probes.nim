# Signature witness for generated codecs and the standard Opt reader.
template ssForwarder*() {.pragma.}

## Compile-time controls for calls spanning the model and system or opt.
## Keep them outside both the model and the decoder: scope affects ranking.

# Nimony ranks fewer inferred types higher. Give each argument its own
# type variable: a shared T or a typed varargs tail can beat an exact
# generic match. Only competing calls to system/opt need these controls.
type NoExact = object
template ssExact*(): NoExact = NoExact()
template ssExact*[A](x: A): NoExact = NoExact()
template ssExact*[A, B](x: A; y: B): NoExact = NoExact()
template ssExact*[A, B, C](x: A; a: B; b: C): NoExact = NoExact()

# Explicit type arguments are not inferred. Do not constrain the actual
# parameters with them: f[int](x) need not take an int.
template ssExplicit*[A](): NoExact = NoExact()
template ssExplicit*[A](x: typed): NoExact = NoExact()
template ssExplicit*[A](x, y: typed): NoExact = NoExact()
template ssExplicit*[A](x, a, b: typed): NoExact = NoExact()
template ssExplicit*[A, B](x, y: typed): NoExact = NoExact()

# Add label variants only on named calls. Otherwise equal positional
# signatures would make the control itself ambiguous. Let sem match the
# original labels, including reordered arguments and opt.get's `default`.
template ssLabels*[A](v: A): NoExact = NoExact()
template ssLabels*[A](o: A): NoExact = NoExact()
template ssLabels*[A, B](o: A; default: B): NoExact = NoExact()
template ssExplicitLabels*[A](v: typed): NoExact = NoExact()
template ssExplicitLabels*[A](o: typed): NoExact = NoExact()
template ssExplicitLabels*[A](o, default: typed): NoExact = NoExact()

# A tie with the control is a match without conversion. When *both*
# sides convert, only the declaration scope could break a cost tie.
template converts(probe: untyped): bool {.untyped.} =
  when compiles(probe): probe is NoExact
  else: false

template ssPrefer*(own, library, control, ownProbe, libraryProbe, useOwn, useLibrary, both: untyped) {.untyped.} =
  # Positive tests only: an untyped template's `not` is overloadable.
  when compiles(own):
    when compiles(library):
      when compiles(control):
        when converts(ownProbe):
          when converts(libraryProbe):
            useOwn
            {.error: "sersir: competing conversions; use a model-local factory".}
          else: useLibrary
        else: useOwn
      else:
        useOwn
        {.error: "sersir: unsupported mixed overload; use a model-local factory".}
    else: useOwn
  else: both
