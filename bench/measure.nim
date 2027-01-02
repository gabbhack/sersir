import std/[monotimes, syncio, algorithm, strutils]

proc measure*(label: string; iterations: int; run: proc (): int; noAlloc = false) =
  ## Warm up and use the result. Print outside the measured interval.
  if iterations <= 0: panic "expected positive iteration count"
  let expected = run()
  var times = default(array[7, float])
  var count = 0
  var sum = 0
  for sample in 0 ..< times.len:
    let before = allocations()
    let start = getMonoTime().ticks
    for i in 0 ..< iterations: sum += run()
    times[sample] = float(getMonoTime().ticks - start) / float(iterations)
    count += allocations() - before
  if sum != expected * iterations * times.len: panic "unstable benchmark"
  times.sort()
  echo label, "\t", formatFloat(times[3], ffDecimal, 2), " ns/op\t", count, " allocations / ", iterations * times.len,
    " ops\tchecksum=", sum
  if noAlloc and count != 0: panic "unexpected allocations: " & label
