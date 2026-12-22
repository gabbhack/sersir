import std/syncio

type Fallback = object
func pick[A, B](x: A; y: B): int = 78
template pick[A](x: A; rest: varargs[typed]): Fallback = Fallback()

func pair[A, B](x: A; y: B): int = 78
template pair[A, B](x: A; y: B): Fallback = Fallback()

echo (pick(1, 2) is Fallback), ":", compiles(pair(1, 2))
