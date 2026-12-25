## Owner module for S03b single-owner, alias, and D2/D2+ privacy boundary tests.
import std/[assertions, opt]
import sersir, named, packed
import checkcalls

type
  # A09: original type, exported alias, and separate nominal ref object.
  Data* {.serde.} = object
    id*: int
  DataAlias* = Data
  DataRef* {.serde.} = ref object
    id*: int
  UnmarkedDataRef* = ref object
    id*: int

  # A47 & §06: explicit owner policies on exported types.
  WithSkipPrivate* {.serde(skipPrivate).} = object
    id*: int
    cache {.defaultValue: "init".}: string

  WithSkippedField* {.serde.} = object
    number*: int
    secret {.skipped, defaultValue: 19.}: int

  WithIncluded* {.serde.} = object
    number*: int
    secret {.included.}: int

  # A54: single owner generic family.
  OwnedBox*[T] {.serde.} = object
    item*: T
    tag {.skipped, defaultValue: 7.}: int

  UnmarkedBox*[T] = object
    item*: T

  # A56: exported ref object, generic ref object, and generic `when`.
  PublicRefBad* {.serde.} = ref object
    id*: int
    secret: int

  PublicRefOk* {.serde.} = ref object
    id*: int
    secret {.included.}: int

  PublicRefBoxBad*[T] {.serde.} = ref object
    item*: T
    secret: int

  PublicRefBoxOk*[T] {.serde.} = ref object
    item*: T
    secret {.skipped, defaultValue: 11.}: int

  PublicWhenBox*[T] {.serde.} = object
    item*: T
    when T is int:
      intSecret: int
    else:
      otherSecret {.skipped, defaultValue: "none".}: string

  # A57: unexported Hidden without policy (legal locally, rejected on public boundary).
  Hidden {.serde.} = object
    id*: int
    cache: string

  PublicAliasOfHidden* = Hidden

  # A57: completely excluded edges do NOT publish Hidden.
  EnvelopeExcludedField* {.serde.} = object
    id*: int
    hidden* {.skipped.}: Hidden

  EnvelopeExcludedPriv* {.serde(skipPrivate).} = object
    id*: int
    hidden: Hidden

  # A57: Hidden WITH explicit owner policy is allowed across public boundaries.
  HiddenAllowed {.serde.} = object
    id*: int
    cache {.skipped, defaultValue: "local".}: string
    revision {.included.}: int

  PublicAliasAllowed* = HiddenAllowed

  EnvelopeAllowed* {.serde.} = object
    direct*: HiddenAllowed
    items*: seq[HiddenAllowed]
    maybe*: Opt[HiddenAllowed]

  # A57: private base WITH policy vs WITHOUT policy.
  BareBaseNoPolicy = object of RootObj
    cache: string

  ChildOfBareBase* {.serde(skipPrivate).} = object of BareBaseNoPolicy
    id*: int

  AllowedBase {.skipPrivate.} = object of RootObj
    cache {.defaultValue: "base".}: string

  ChildOfAllowedBase* {.serde.} = object of AllowedBase
    id*: int

  IncludedBase = object of RootObj
    cache {.included.}: string

  ChildOfIncludedBase* {.serde.} = object of IncludedBase
    id*: int

  # A57: public envelope exposing bare Hidden (used in negative tests).
  EnvelopeBadDirect* {.serde(skipPrivate).} = object
    h*: Hidden

  EnvelopeBadSeq* {.serde(skipPrivate).} = object
    items*: seq[Hidden]

  EnvelopeBadOpt* {.serde(skipPrivate).} = object
    maybe*: Opt[Hidden]

# Factories and read-only accessors (never export private fields).
proc makeSkipPrivate*(): WithSkipPrivate = WithSkipPrivate(id: 1, cache: "live")
proc cacheValue*(x: WithSkipPrivate): string = x.cache

proc makeSkippedField*(): WithSkippedField = WithSkippedField(number: 7, secret: 5)
proc secretValue*(x: WithSkippedField): int = x.secret

proc makeIncluded*(): WithIncluded = WithIncluded(number: 7, secret: 5)
proc secretValue*(x: WithIncluded): int = x.secret

proc makeOwnedBox*[T](v: T): OwnedBox[T] = OwnedBox[T](item: v, tag: 99)
proc tagValue*[T](x: OwnedBox[T]): int = x.tag

proc makePublicRefOk*(): PublicRefOk = PublicRefOk(id: 3, secret: 42)
proc secretValue*(x: PublicRefOk): int = x.secret

proc makePublicRefBoxOk*[T](v: T): PublicRefBoxOk[T] = PublicRefBoxOk[T](item: v, secret: 88)
proc secretValue*[T](x: PublicRefBoxOk[T]): int = x.secret

proc makeWhenStr*(): PublicWhenBox[string] = PublicWhenBox[string](item: "ok", otherSecret: "priv")
proc otherSecretValue*(x: PublicWhenBox[string]): string = x.otherSecret

proc makePublicAliasOfHidden*(): PublicAliasOfHidden = PublicAliasOfHidden(id: 1, cache: "secret")
proc makeEnvelopeExcludedField*(): EnvelopeExcludedField =
  EnvelopeExcludedField(id: 4, hidden: Hidden(id: 9, cache: "x"))
proc makeEnvelopeExcludedPriv*(): EnvelopeExcludedPriv =
  EnvelopeExcludedPriv(id: 5, hidden: Hidden(id: 9, cache: "y"))
proc hiddenId*(x: EnvelopeExcludedField): int = x.hidden.id
proc hiddenId*(x: EnvelopeExcludedPriv): int = x.hidden.id

proc makeAllowedAlias*(): PublicAliasAllowed =
  PublicAliasAllowed(id: 2, cache: "drop", revision: 9)
proc makeEnvelopeAllowed*(): EnvelopeAllowed =
  let h = HiddenAllowed(id: 2, cache: "drop", revision: 9)
  EnvelopeAllowed(direct: h, items: @[h], maybe: some(h))
proc allowedCheck*(h: PublicAliasAllowed): (int, string, int) = (h.id, h.cache, h.revision)
proc allowedCheck*(e: EnvelopeAllowed): (int, string, int) = (e.direct.id, e.direct.cache, e.direct.revision)

proc makeAllowedChild*(): ChildOfAllowedBase = ChildOfAllowedBase(cache: "live", id: 8)
proc baseCache*(x: ChildOfAllowedBase): string = x.cache

proc makeIncludedChild*(): ChildOfIncludedBase = ChildOfIncludedBase(cache: "keep", id: 9)
proc baseCache*(x: ChildOfIncludedBase): string = x.cache

# A47: both explicit owner policies work inside the declaring module as well.
proc runOwnerPolicies*() =
  var kw1 = default(KeyWriter)
  assert must(encode(kw1, WithSkipPrivate(id: 3, cache: "live"))) == @["id"]
  var in1 = script(@["id", "cache"], @[3, 1])
  let sp1 = must(decode(in1, WithSkipPrivate))
  assert sp1.id == 3 and sp1.cache == "init"
  var in2 = script(@["id"], @[4])
  let sp2 = must(decode(in2, WithSkipPrivate))
  assert sp2.id == 4 and sp2.cache == "init"

  var kw2 = default(KeyWriter)
  assert must(encode(kw2, WithSkippedField(number: 7, secret: 5))) == @["number"]
  var in3 = script(@["number", "secret"], @[7, 5])
  let sk1 = must(decode(in3, WithSkippedField))
  assert sk1.number == 7 and sk1.secret == 19
  var in4 = script(@["number"], @[7])
  let sk2 = must(decode(in4, WithSkippedField))
  assert sk2.number == 7 and sk2.secret == 19

# A57: local use of bare Hidden inside its declaring module is allowed and
# must NEVER cache local permission for public boundaries or external clients.
proc runLocalHidden*() =
  var w = default(PackedWriter)
  let bytes = must(encode(w, Hidden(id: 12, cache: "local")))
  var r = reader(bytes)
  let restored = must(decode(r, Hidden))
  assert restored.id == 12 and restored.cache == "local"
  var kw = default(KeyWriter)
  assert must(encode(kw, Hidden(id: 12, cache: "local"))) == @["id", "cache"]
