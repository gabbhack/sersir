import std/opt
import sersir

type
  Address* {.serde(renameAll(SnakeCase)).} = object
    postCode*: string
    city*: string
    street*: string
  Customer* {.serde.} = object
    id*: int
    name* {.aliases("user").}: string
    email*: Opt[string]
    address*: Address
  Item* {.serde.} = object
    sku*: string
    units* {.defaultValue: 1.}: int
    price*: int
  State* = enum pending, shipped
  Delivery* {.serde.} = object
    case state*: State
    of pending: discard
    of shipped: tracking*: string
  Order* {.serde.} = object
    id*: int
    customer*: Customer
    items*: seq[Item]
    delivery*: Delivery
    paid*: bool
  Page*[T] {.serde.} = object
    items*: seq[T]
    cursor*: int
