## app check runs every case without a timer. app CASE OPS runs one batch
## in a fresh process, with the same checks as the preflight.
import std/[syncio, cmdline, monotimes, parseutils]
import fixtures, lifetime
include identity

proc peak() =
  # The parent's pre-exec high-water mark can contaminate wait4(2).
  var f: File
  if not open(f, "/proc/self/status"): panic "cannot read peak RSS"
  var line = ""
  while f.readLine(line):
    if line.len >= 6 and line[0 .. 5] == "VmHWM:":
      echo line
      close(f)
      return
  panic "missing VmHWM"

proc batch(run: proc (): int; ops: int): int =
  result = 0
  for i in 0 ..< ops: result += run()

proc sample(name: string; run: proc (): int; ops: int; verify: bool) =
  let expected = run()
  if batch(run, 1024) != 1024 * expected: panic "unstable warm-up"
  drain()
  let startHeap = getOccupiedMem()
  var total, metric: int
  if verify:
    total = batch(run, ops)
    metric = 0
  else:
    when defined(nimTypeNames):
      let start = allocations()
      total = batch(run, ops)
      metric = allocations() - start
    else:
      let start = getMonoTime().ticks
      total = batch(run, ops)
      metric = int(getMonoTime().ticks - start)
  let pending = getOccupiedMem() - startHeap
  drain()
  let residual = getOccupiedMem() - startHeap
  if total != ops * expected: panic "unstable checksum"
  echo "sample ", name, " ", ops, " ", total, " ", metric, " ", pending, " ", residual
  if residual != 0: panic "live heap changed after collection"

proc main() =
  let selection = paramStr(1)
  let verify = selection == "check"
  var n = 4096
  if verify:
    checkLifetime()
  else:
    let arg = paramStr(2)
    if parseInt(arg, n) != arg.len or n <= 0: panic "bad iteration count"
  template bench(name: string; run: untyped) =
    if verify or selection == name: sample(name, run, n, verify)
  bench("core/value", coreValue)
  bench("core/flat", coreFlat)
  bench("core/write", coreWrite)
  bench("core/tree", coreTree)
  bench("core/encode", coreEncode)
  bench("core/fail", coreFail)
  bench("core/owned", coreOwned)
  bench("core/borrowed", coreBorrowed)
  bench("json/value", jsonValue)
  bench("json/flat", jsonFlat)
  bench("json/write", jsonWrite)
  bench("json/tree", jsonNested)
  bench("json/encode", jsonEncode)
  bench("json/fail", jsonFail)
  bench("json/owned", jsonOwned)
  bench("json/retained", jsonRetained)
  bench("json/borrowed", jsonBorrowed)
  bench("mp/value", mpValue)
  bench("mp/flat", mpFlat)
  bench("mp/write", mpWrite)
  bench("mp/tree", mpTree)
  bench("mp/encode", mpEncode)
  bench("mp/fail", mpFail)
  bench("mp/owned", mpOwned)
  bench("mp/borrowed", mpBorrowed)
  if not verify: peak()

main()
