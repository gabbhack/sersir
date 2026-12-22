import std/syncio
from owner import nil

type Id = distinct int
func pick*(v: Id): bool = false

template regular(): untyped = owner.pick(Id(1))
template deferred(): untyped {.untyped.} = owner.pick(Id(1))

let a = owner.pick(Id(1))
let b = regular()
let c = deferred()
echo a, ":", b, ":", c
