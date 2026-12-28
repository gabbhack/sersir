## Only the billing system's paper invoice flag uses "Y" and "N".
import std/[assertions, syncio]
import sersir, sersir_json

type
  YesNo = object
  Preferences {.serde(renameAll(SnakeCase)).} = object
    paperInvoice {.with(YesNo).}: bool
    emailAlerts: bool

proc serialize[S: Serializer](s: var S; enabled: bool; tag: typedesc[YesNo]) {.raises: SerdeFailure.} =
  serialize(s, if enabled: "Y" else: "N")

proc deserialize[D: Deserializer](d: var D; t: typedesc[bool]; tag: typedesc[YesNo]): bool {.raises: SerdeFailure.} =
  case deserialize(d, string)
  of "Y": true
  of "N": false
  else: reject(invalidValue, "expected Y or N")

try:
  var prefs = fromJson("""{"paper_invoice":"N","email_alerts":false}""", Preferences)
  assert not prefs.paperInvoice and not prefs.emailAlerts
  prefs.paperInvoice = true
  let output = toJson(prefs)
  assert output == """{"paper_invoice":"Y","email_alerts":false}"""
  echo output
except SerdeFailure as failure:
  panic diagnostic(failure).message

try:
  discard fromJson("""{"paper_invoice":"yes","email_alerts":true}""", Preferences)
  panic "expected an unknown flag to fail"
except SerdeFailure as failure:
  let e = diagnostic(failure)
  assert e.kind == invalidValue and e.path == "/paper_invoice"
