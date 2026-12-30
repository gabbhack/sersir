## Structural concepts and compile-time record-mode guards for Protocol 4.
{.feature: "staticContracts".}
import sersir/[protocol, keys]

# Keep the generator's marker independent of codecs and their plugins.
template ssForwarder*() {.pragma.}
  ## Mark generated codecs and the standard Opt reader for cycle detection.

type
  Skippable* = concept of Deserializer
    proc skipValue(d: var Self) {.raises: SerdeFailure.}

  MatchedFields* = concept of NamedDeserializer
    proc nextMatchedField(d: var Self; index: RecordPosition; names: openArray[string]; expected: SpellingHint;
        plan: openArray[KeyPlanEntry]; canSkip: bool): MatchedField {.raises: SerdeFailure.}

  StaticField* = concept
    proc writeStaticField(s: var Self; index: RecordPosition; key: static[string]) {.raises: SerdeFailure.}

proc checkWriteMode*[S](t: typedesc[S]) {.inline.} =
  ## Enforce exactly one static record mode (`NamedLayout` or `PositionalLayout`).
  when S is NamedSerializer and S is PositionalSerializer:
    {.error: "sersir: serializer declares both NamedLayout and PositionalLayout recordMode".}
  elif S isnot NamedSerializer and S isnot PositionalSerializer:
    {.error: "sersir: serializer must declare recordMode returning NamedLayout or PositionalLayout".}

proc checkReadMode*[D](t: typedesc[D]) {.inline.} =
  ## Enforce exactly one static record mode and its matching `nextField` signature.
  when D is NamedDeserializer and D is PositionalDeserializer:
    {.error: "sersir: deserializer declares both NamedLayout and PositionalLayout recordMode".}
  elif D isnot NamedDeserializer and D isnot PositionalDeserializer:
    {.error: "sersir: deserializer must declare one recordMode (NamedLayout with NamedField, or PositionalLayout with PositionalField)".}
