import sersir

type
  Code* = distinct int
  FieldRow*[T] {.serde.} = object
    key* {.aliases("a/~"), via(int), validate(checkCode).}: Code
    tail* {.via(T).}: T
  Port* {.serde(via(int), validate(inRange)).} = object
    number*: int

func fromWire*(x: int; t: typedesc[Code]): Code = Code(x + 1)
func toWire*(x: Code; w: typedesc[int]): int = int(x) - 1
proc checkCode*(x: Code) {.raises: SerdeFailure.} =
  if int(x) == 1: reject(outOfRange, "reserved")
proc fromWire*[T](x: T; t: typedesc[T]): T {.raises: SerdeFailure.} = x
proc toWire*[T](x: T; w: typedesc[T]): T {.raises: SerdeFailure.} = x
func fromWire*(x: int; t: typedesc[Port]): Port = Port(number: x)
func toWire*(x: Port; w: typedesc[int]): int = x.number
proc inRange*(x: Port) {.raises: SerdeFailure.} =
  if x.number == 0: reject(outOfRange, "zero port")

type Generic*[T] {.serde(via(T)).} = object
  h*: T
func fromWire*[T](v: T; t: typedesc[Generic[T]]): Generic[T] = Generic[T](h: v)
func toWire*[T](v: Generic[T]; w: typedesc[T]): T = v.h
