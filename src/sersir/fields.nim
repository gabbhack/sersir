## Structural markers for the optional record layout and key lookup operations.
## Accept both a void namedFields procedure and a bool marker template.
{.feature: "staticContracts".}
import sersir/[protocol, keys]

type
  NamedRecord = concept
    proc namedFields(adapter: Self)
  NamedMarker = concept
    proc namedFields(adapter: Self): bool
  NamedFields* = NamedRecord or NamedMarker
  KnownFields* = concept
    proc nextKnownField(d: var Self; index: RecordPosition; names: openArray[string]): KnownKey {.raises: SerdeFailure.}
  PlannedFields* = concept
    proc nextPlannedField(d: var Self; index: RecordPosition; names: openArray[string]; expected: SpellingHint;
        plan: openArray[int]; canSkip: bool): PlanMatch {.raises: SerdeFailure.}
