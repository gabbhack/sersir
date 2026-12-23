import sersir

type
  Code* = distinct int
  FieldRow*[T] {.serde.} = object
    key* {.aliases("a/~"), fromWire(int, lift), into(lower), validate(checkCode).}: Code
    tail* {.tryFrom(T, keep[T]), tryInto(keep[T]).}: T
  Port* {.serdeOptions(fromWire(int, portFrom), into(portTo), validate(inRange)).} = object
    number*: int

func lift*(x: int): Code = Code(x + 1)
func lower*(x: Code): int = int(x) - 1
proc checkCode*(x: Code) {.raises: SerdeFailure.} =
  if int(x) == 1: reject(outOfRange, "reserved")
proc keep*[T](x: T): T {.raises: SerdeFailure.} = x
func portFrom*(x: int): Port = Port(number: x)
func portTo*(x: Port): int = x.number
proc inRange*(x: Port) {.raises: SerdeFailure.} =
  if x.number == 0: reject(outOfRange, "zero port")

deriveSerde(Port)

type Generic*[T] {.serde(fromWire(T, wrap[T]), into(unwrap[T])).} = object
  h*: T
func wrap*[T](v: T): Generic[T] = Generic[T](h: v)
func unwrap*[T](v: Generic[T]): T = v.h
