## Structural markers for the optional record layout and key lookup operations.
## Accept both a void namedFields procedure and a bool marker template.
import sersir/protocol

type
  NamedRecord = concept
    proc namedFields(adapter: Self)
  NamedMarker = concept
    proc namedFields(adapter: Self): bool
  NamedFields* = NamedRecord or NamedMarker
  KnownFields* = concept
    proc nextKnownField(d: var Self; index: int; names: openArray[string]): FieldKey {.raises: SerdeFailure.}
  PlannedFields* = concept
    proc nextPlannedField(d: var Self; index: int; names: openArray[string]; expected: int;
        plan: openArray[int]; canSkip: bool; unknown: var string): int {.raises: SerdeFailure.}
