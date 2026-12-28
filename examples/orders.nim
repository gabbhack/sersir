## Accept the old quantity key, then write the current order format.
import std/[assertions, syncio]
import sersir, sersir_json

type
  OrderId {.serde(transparent).} = object
    code: string
  Line {.serde.} = object
    sku: string
    quantity {.aliases("qty"), defaultValue: 1, validate(checkQuantity).}: int
  Order {.serde(renameAll(SnakeCase)).} = object
    orderId: OrderId
    items: seq[Line]

proc checkQuantity(n: int) {.raises: SerdeFailure.} =
  if n < 1: reject(invalidValue, "quantity must be positive")

let input = """{"order_id":"A17","items":[{"sku":"pen","qty":2},{"sku":"pad"}]}"""
try:
  let order = fromJson(input, Order)
  assert order.orderId.code == "A17" and order.items[1].quantity == 1
  let output = toJson(order)
  assert output == """{"order_id":"A17","items":[{"sku":"pen","quantity":2},{"sku":"pad","quantity":1}]}"""
  echo output
except SerdeFailure as failure:
  panic diagnostic(failure).message

try:
  discard fromJson("""{"order_id":"A18","items":[{"sku":"pen"},{"sku":"pad","qty":0}]}""", Order)
  panic "expected an invalid quantity"
except SerdeFailure as failure:
  let e = diagnostic(failure)
  assert e.kind == invalidValue and e.path == "/items/1/qty"
