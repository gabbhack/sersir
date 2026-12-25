## Owner module for cross-module S21 flatten tests (A26, A27, A50, A69, A82).
import sersir

proc nonEmpty*(s: string) {.raises: SerdeFailure.} =
  if s.len == 0: reject(invalidValue, "empty value")

type
  # A26: child WITHOUT flattenable (cannot be flattened even via wrapper/alias)
  ClosedChild* {.serde(renameAll(SnakeCase)).} = object
    secretCode*: string

  ClosedAlias* = ClosedChild

  # A27 / A69: owner explicitly grants flattenable + SnakeCase + alias + leaf validator
  Address* {.serde(flattenable, renameAll(SnakeCase)).} = object
    postalCode* {.aliases("zip"), validate(nonEmpty).}: string
    city*: string

  # A50: exported flattenable child with private cache explicitly skipped by owner
  WithPrivateSkip* {.serde(flattenable, skipPrivate).} = object
    label*: string
    cache {.defaultValue: 19.}: int

  # A50: exported flattenable child with private field lacking owner policy (must fail on public boundary!)
  MissingPrivatePolicy* {.serde(flattenable).} = object
    label*: string
    secret: int

  # A50: unmarked opaque base with private field (for testing inaccessible base constructor)
  OpaqueBase* {.inheritable.} = object
    hidden: int

  # A82: flattenable empty record, generic, and inherited hierarchy (base before derived)
  EmptyPart* {.serde(flattenable).} = object

  GenericMeta*[T] {.serde(flattenable, renameAll(SnakeCase)).} = object
    metaKey* {.aliases("mk").}: T

  BaseInfo* {.serde(flattenable, renameAll(SnakeCase)), inheritable.} = object
    baseId*: int
  DerivedInfo* {.serde(flattenable, renameAll(SnakeCase)).} = object of BaseInfo
    derivedName* {.aliases("dn"), validate(nonEmpty).}: string

func cacheOf*(x: WithPrivateSkip): int = x.cache
func makeWithPrivateSkip*(label: string; cache: int): WithPrivateSkip =
  WithPrivateSkip(label: label, cache: cache)
