## S03b positive tests: single owner, alias use without registration, D2/D2+
## explicit owner policies, generic/ref exportness, and excluded-edge privacy.
import std/[assertions, opt]
import sersir, named, packed
import checkcalls
import privacybridge

# A57: local use of unexported Hidden inside privacyowner works first.
runLocalHidden()
# A47: explicit owner policies work inside the declaring module.
runOwnerPolicies()

# A09: DataAlias uses Data without separate registration; nominal ref types stay distinct.
when UnmarkedDataRef is Serializable[PackedWriter]: {.error: "unmarked nominal ref inherited Data".}
when UnmarkedDataRef is Deserializable[PackedReader]: {.error: "unmarked nominal ref inherited Data".}
when ref Data is Serializable[PackedWriter]: {.error: "ref Data inherited value Data".}
when ref Data is Deserializable[PackedReader]: {.error: "ref Data inherited value Data".}
var wData = default(PackedWriter)
let dataBytes = must(encode(wData, DataAlias(id: 7)))
assert dataBytes == @[7'u8]
var rAlias = reader(@[13'u8])
let aliasVal: DataAlias = must(decode(rAlias, DataAlias))
assert aliasVal.id == 13

var wRef = default(PackedWriter)
let refBytes = must(encode(wRef, DataRef(id: 21)))
assert refBytes == @[21'u8]
var rRef = reader(@[22'u8])
let refVal = must(decode(rRef, DataRef))
assert refVal.id == 22

# A47: skipPrivate on exported type (with and without input key).
var kwSkipPriv = default(KeyWriter)
assert must(encode(kwSkipPriv, makeSkipPrivate())) == @["id"]
var inSkipPriv = script(@["id", "cache"], @[4, 99])
let sp = must(decode(inSkipPriv, WithSkipPrivate))
assert sp.id == 4 and cacheValue(sp) == "init"
var inSkipPrivAbsent = script(@["id"], @[5])
let sp2 = must(decode(inSkipPrivAbsent, WithSkipPrivate))
assert sp2.id == 5 and cacheValue(sp2) == "init"

# A47 & §06: skipped + defaultValue: 19 on exported type (with and without input key).
var kwSkipped = default(KeyWriter)
assert must(encode(kwSkipped, makeSkippedField())) == @["number"]
var inWithSecret = script(@["number", "secret"], @[7, 5])
let sk1 = must(decode(inWithSecret, WithSkippedField))
assert sk1.number == 7 and secretValue(sk1) == 19
var inNoSecret = script(@["number"], @[7])
let sk2 = must(decode(inNoSecret, WithSkippedField))
assert sk2.number == 7 and secretValue(sk2) == 19

# §06: included private field across 3 modules (owner -> bridge -> client).
var kwInc = default(KeyWriter)
assert must(encode(kwInc, makeIncluded())) == @["number", "secret"]
var wInc = default(PackedWriter)
assert must(encode(wInc, makeIncluded())) == @[7'u8, 5]
var rInc = reader(@[7'u8, 5])
let incVal = must(decode(rInc, WithIncluded))
assert incVal.number == 7 and secretValue(incVal) == 5

# A54: single owner generic family across specializations + local wrapper + custom codec.
var kwBoxInt = default(KeyWriter)
assert must(encode(kwBoxInt, makeOwnedBox(10))) == @["item"]
var wBoxSeq = default(PackedWriter)
let boxSeqBytes = must(encode(wBoxSeq, @[makeOwnedBox(3), makeOwnedBox(4)]))
assert boxSeqBytes == @[2'u8, 3, 4]
var rBoxSeq = reader(@[2'u8, 8, 9])
let boxSeq = must(decode(rBoxSeq, seq[OwnedBox[int]]))
assert boxSeq.len == 2 and boxSeq[0].item == 8 and tagValue(boxSeq[0]) == 7 and boxSeq[1].item == 9
var rBoxBool = reader(@[1'u8])
let boxBool = must(decode(rBoxBool, OwnedBox[bool]))
assert boxBool.item and tagValue(boxBool) == 7

type
  LocalBoxWrap {.serde.} = object
    inner: OwnedBox[int]
  UnmarkedCodec = object
  LocalWithCodec {.serde.} = object
    box {.with(UnmarkedCodec).}: UnmarkedBox[int]

proc serialize*[S: Serializer](s: var S; v: UnmarkedBox[int]; c: typedesc[UnmarkedCodec]) {.raises: SerdeFailure.} =
  serialize(s, v.item)

proc deserialize*[D: Deserializer](d: var D; t: typedesc[UnmarkedBox[int]]; c: typedesc[UnmarkedCodec]): UnmarkedBox[
    int] {.raises: SerdeFailure.} =
  UnmarkedBox[int](item: deserialize(d, int))

var wWrap = default(PackedWriter)
assert must(encode(wWrap, LocalBoxWrap(inner: makeOwnedBox(15)))) == @[15'u8]
var rWrap = reader(@[16'u8])
assert must(decode(rWrap, LocalBoxWrap)).inner.item == 16

var wCustom = default(PackedWriter)
assert must(encode(wCustom, LocalWithCodec(box: UnmarkedBox[int](item: 25)))) == @[25'u8]
var rCustom = reader(@[26'u8])
assert must(decode(rCustom, LocalWithCodec)).box.item == 26

# A56: exported ref object, generic ref object, and active generic `when` arm with policy.
var wRefOk = default(PackedWriter)
assert must(encode(wRefOk, makePublicRefOk())) == @[3'u8, 42]
var rRefOk = reader(@[4'u8, 43])
let ro = must(decode(rRefOk, PublicRefOk))
assert ro.id == 4 and secretValue(ro) == 43

var wRefBox = default(PackedWriter)
assert must(encode(wRefBox, makePublicRefBoxOk(5))) == @[5'u8]
var rRefBox = reader(@[6'u8])
let rbo = must(decode(rRefBox, PublicRefBoxOk[int]))
assert rbo.item == 6 and secretValue(rbo) == 11

# Inactive `when T is int` arm has bare private field, but active `string` arm has skipped policy.
var kwWhen = default(KeyWriter)
assert must(encode(kwWhen, makeWhenStr())) == @["item"]
var rWhen = reader(@[2'u8, 104'u8, 105'u8])
let ws = must(decode(rWhen, PublicWhenBox[string]))
assert ws.item == "hi" and otherSecretValue(ws) == "none"

# A57: completely excluded edges do NOT publish bare Hidden.
var kwExcl1 = default(KeyWriter)
assert must(encode(kwExcl1, makeEnvelopeExcludedField())) == @["id"]
var rExcl1 = reader(@[11'u8])
let ex1 = must(decode(rExcl1, EnvelopeExcludedField))
assert ex1.id == 11 and hiddenId(ex1) == 0

var kwExcl2 = default(KeyWriter)
assert must(encode(kwExcl2, makeEnvelopeExcludedPriv())) == @["id"]
var rExcl2 = reader(@[12'u8])
let ex2 = must(decode(rExcl2, EnvelopeExcludedPriv))
assert ex2.id == 12 and hiddenId(ex2) == 0

# A57: HiddenAllowed with owner policy works via exported alias and Envelope (direct, seq, Opt).
var kwAllowAlias = default(KeyWriter)
assert must(encode(kwAllowAlias, makeAllowedAlias())) == @["id", "revision"]
var rAllowAlias = reader(@[2'u8, 9])
let aa = must(decode(rAllowAlias, PublicAliasAllowed))
assert allowedCheck(aa) == (2, "local", 9)

var wEnvAllow = default(PackedWriter)
let envBytes = must(encode(wEnvAllow, makeEnvelopeAllowed()))
var rEnvAllow = reader(envBytes)
let envVal = must(decode(rEnvAllow, EnvelopeAllowed))
assert allowedCheck(envVal) == (2, "local", 9)
assert envVal.items.len == 1 and allowedCheck(envVal.items[0]) == (2, "local", 9)
assert envVal.maybe.isSome

# A57: private bases with owner skipPrivate or included work through public child.
var kwChild = default(KeyWriter)
assert must(encode(kwChild, makeAllowedChild())) == @["id"]
var rChild = reader(@[8'u8])
let ch = must(decode(rChild, ChildOfAllowedBase))
assert ch.id == 8 and baseCache(ch) == "base"

var kwIncChild = default(KeyWriter)
assert must(encode(kwIncChild, makeIncludedChild())) == @["cache", "id"]
var wIncChild = default(PackedWriter)
let incChildBytes = must(encode(wIncChild, makeIncludedChild()))
var rIncChild = reader(incChildBytes)
let incCh = must(decode(rIncChild, ChildOfIncludedBase))
assert incCh.id == 9 and baseCache(incCh) == "keep"
