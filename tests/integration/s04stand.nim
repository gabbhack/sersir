## S04 §06 3-module JSON stand (s04owner -> s04bridge -> client, NO deriveSerde):
## verifies A48, A49, A55, A58, and A111 on real JSON wire representations.
import checkcalls
import std/[assertions, opt]
import sersir, sersir_json
import s04bridge

# A55: client type named `skipPrivate` does not affect owner `{.serde(skipPrivate).}`.
type skipPrivate = object
  z: int
let _ = skipPrivate(z: 1)

# A48 / A58: `included` private field across 3 modules (write + independent JSON read).
assert must(toJson(makeModelIncluded(7, 5))) == """{"number":7,"secret":5}"""
let inc = must(fromJson("""{"number":7,"secret":5}""", ModelIncluded))
assert inc.number == 7 and secretValue(inc) == 5

# A58: `skipped` with defaultValue: 19 -> no outgoing key, incoming "secret":5 keeps 19.
assert must(toJson(makeModelSkipped(7, 5))) == """{"number":7}"""
let skWithInput = must(fromJson("""{"number":7,"secret":5}""", ModelSkipped))
assert skWithInput.number == 7 and secretValue(skWithInput) == 19
let skAbsent = must(fromJson("""{"number":7}""", ModelSkipped))
assert skAbsent.number == 7 and secretValue(skAbsent) == 19

# A58 / A55: `skipPrivate` on owner type -> no outgoing key, incoming "secret":5 keeps 19.
assert must(toJson(makeModelSkipPrivate(7, 5))) == """{"number":7}"""
let spWithInput = must(fromJson("""{"number":7,"secret":5}""", ModelSkipPrivate))
assert spWithInput.number == 7 and secretValue(spWithInput) == 19
let spAbsent = must(fromJson("""{"number":7}""", ModelSkipPrivate))
assert spAbsent.number == 7 and secretValue(spAbsent) == 19

assert must(toJson(makeSkipPrivateModel(4, 99))) == """{"id":4}"""
let spm = must(fromJson("""{"id":4,"hidden":88}""", SkipPrivateModel))
assert spm.id == 4 and hiddenValue(spm) == 11

# A58 positive control: exported field without `included` works directly in client.
let ctrl = ModelExportedControl(number: 7, secret: 5)
assert ctrl.number == 7 and ctrl.secret == 5
assert must(toJson(ctrl)) == """{"number":7,"secret":5}"""
let ctrlBack = must(fromJson("""{"number":7,"secret":5}""", ModelExportedControl))
assert ctrlBack.number == 7 and ctrlBack.secret == 5

# A111 on JSON: non-nil generic inherited ref object + nested when, and controlled nil rejection.
let dInt = RefDerived[int](baseId: 10, payload: 20, intTag: 30, label: "ok")
assert must(toJson(dInt)) == """{"base_id":10,"payload":20,"int_tag":30,"label":"ok"}"""
let dIntBack = must(fromJson("""{"base_id":10,"payload":20,"int_tag":30,"label":"ok"}""", RefDerived[int]))
assert cast[pointer](dIntBack) != nil and dIntBack.baseId == 10 and dIntBack.intTag == 30

let nilEmpty = cast[EmptyRef](nil)
let eNilEmpty = rejected(toJson(nilEmpty))
assert eNilEmpty.kind == invalidValue and eNilEmpty.path == ""

let nilDerived = cast[RefDerived[int]](nil)
let eNilDerived = rejected(toJson(nilDerived))
assert eNilDerived.kind == invalidValue and eNilDerived.path == ""

# Reading JSON null into bare ref object -> wrongType; into Opt[ref] -> none.
let eNullBare = rejected(fromJson("null", RefDerived[int]))
assert eNullBare.kind == wrongType and eNullBare.path == ""
assert must(fromJson("null", Opt[RefDerived[int]])).isNone
assert must(toJson(none[RefDerived[int]]())) == "null"
