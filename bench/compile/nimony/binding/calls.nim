import std/syncio
from owner import nil

type Id = distinct int
func pick*[T](v: Id): bool = false

echo owner.pick(Id(1)), ":", owner.pick[Id](Id(1))
