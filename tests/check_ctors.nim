## Verify exact parity between SchemaPlan/cost.nim constructor estimates and
## actual emitted `(oconstr ...)` nodes in Nimony `.s.nif` output (R4 / S12).
import std/[envvars, os, osproc, strutils, syncio, tables]
from std/dirs import removeDir
from std/paths import path

const
  ParitySource = """
import std/strutils
import sersir, named
import sersir/plugin/markers

type
  Part9 {.serde(flattenable).} = object
    case flag9: bool
    of true: v9: int
    else: discard

  DepRow {.serde.} = object
    case flag0: bool
    of true: v0: int
    else: discard
    case flag1: bool
    of true: v1: int
    else: discard
    case flag2: bool
    of true: v2: int
    else: discard
    case needed: bool
    of true: field9 {.flatten.}: Part9
    else: discard

  DeepLeaf {.serde(flattenable).} = object
    case lf: bool
    of true: lv: int
    else: discard

  DeepMid {.serde(flattenable).} = object
    case mf0: bool
    of true: mv0: int
    else: discard
    case mneed: bool
    of true: leaf {.flatten.}: DeepLeaf
    else: discard

  DeepRow {.serde.} = object
    case rf0: bool
    of true: rv0: int
    else: discard
    case rf1: bool
    of true: rv1: int
    else: discard
    case rneed: bool
    of true: mid {.flatten.}: DeepMid
    else: discard

  PlainPart {.serde(flattenable).} = object
    p: int

  PlainRow {.serde.} = object
    case pf0: bool
    of true: pv0: int
    else: discard
    case pneed: bool
    of true: plain {.flatten.}: PlainPart
    else: discard

  P0 {.serde(flattenable).} = object
    case pf0: bool
    of true: pv0: int
    else: discard
  P1 {.serde(flattenable).} = object
    case pf1: bool
    of true: pv1: int
    else: discard
  P2 {.serde(flattenable).} = object
    case pf2: bool
    of true: pv2: int
    else: discard
  P3 {.serde(flattenable).} = object
    case pf3: bool
    of true: pv3: int
    else: discard
  P4 {.serde(flattenable).} = object
    case pf4: bool
    of true: pv4: int
    else: discard
  P5 {.serde(flattenable).} = object
    case pf5: bool
    of true: pv5: int
    else: discard
  P6 {.serde(flattenable).} = object
    case pf6: bool
    of true: pv6: int
    else: discard
  P7 {.serde(flattenable).} = object
    case pf7: bool
    of true: pv7: int
    else: discard
  P8 {.serde(flattenable).} = object
    case pf8: bool
    of true: pv8: int
    else: discard
  P9 {.serde(flattenable).} = object
    case pf9: bool
    of true: pv9: int
    else: discard

  Row10_0 {.serde.} = object
    case a0: bool
    of true: v0: int
    else: discard
    case a1: bool
    of true: v1: int
    else: discard
    case a2: bool
    of true: v2: int
    else: discard
    case a3: bool
    of true: v3: int
    else: discard
    case a4: bool
    of true: v4: int
    else: discard
    case a5: bool
    of true: v5: int
    else: discard
    case a6: bool
    of true: v6: int
    else: discard
    case a7: bool
    of true: v7: int
    else: discard
    case a8: bool
    of true: v8: int
    else: discard
    case a9: bool
    of true: v9: int
    else: discard

  Row9_1 {.serde.} = object
    case c0: bool
    of true: w0: int
    else: discard
    case c1: bool
    of true: w1: int
    else: discard
    case c2: bool
    of true: w2: int
    else: discard
    case c3: bool
    of true: w3: int
    else: discard
    case c4: bool
    of true: w4: int
    else: discard
    case c5: bool
    of true: w5: int
    else: discard
    case c6: bool
    of true: w6: int
    else: discard
    case c7: bool
    of true: w7: int
    else: discard
    case c8: bool
    of true: w8: int
    else: discard
    s0 {.flatten.}: P0

  Row8_2 {.serde.} = object
    case d0: bool
    of true: x0: int
    else: discard
    case d1: bool
    of true: x1: int
    else: discard
    case d2: bool
    of true: x2: int
    else: discard
    case d3: bool
    of true: x3: int
    else: discard
    case d4: bool
    of true: x4: int
    else: discard
    case d5: bool
    of true: x5: int
    else: discard
    case d6: bool
    of true: x6: int
    else: discard
    case d7: bool
    of true: x7: int
    else: discard
    t0 {.flatten.}: P0
    t1 {.flatten.}: P1

  Row5_5 {.serde.} = object
    case b0: bool
    of true: u0: int
    else: discard
    case b1: bool
    of true: u1: int
    else: discard
    case b2: bool
    of true: u2: int
    else: discard
    case b3: bool
    of true: u3: int
    else: discard
    case b4: bool
    of true: u4: int
    else: discard
    q0 {.flatten.}: P0
    q1 {.flatten.}: P1
    q2 {.flatten.}: P2
    q3 {.flatten.}: P3
    q4 {.flatten.}: P4

  Row0_10 {.serde.} = object
    r0 {.flatten.}: P0
    r1 {.flatten.}: P1
    r2 {.flatten.}: P2
    r3 {.flatten.}: P3
    r4 {.flatten.}: P4
    r5 {.flatten.}: P5
    r6 {.flatten.}: P6
    r7 {.flatten.}: P7
    r8 {.flatten.}: P8
    r9 {.flatten.}: P9

when not ("ctors=16+2" in ssPlanDump((DepRow, ))): {.error: "DepRow ctors mismatch".}
when not ("ctors=8+6" in ssPlanDump((DeepRow, ))): {.error: "DeepRow ctors mismatch".}
when not ("ctors=4+1" in ssPlanDump((PlainRow, ))): {.error: "PlainRow ctors mismatch".}
when not ("ctors=1024+0" in ssPlanDump((Row10_0, ))): {.error: "Row10_0 ctors mismatch".}
when not ("ctors=512+2" in ssPlanDump((Row9_1, ))): {.error: "Row9_1 ctors mismatch".}
when not ("ctors=256+4" in ssPlanDump((Row8_2, ))): {.error: "Row8_2 ctors mismatch".}
when not ("ctors=32+10" in ssPlanDump((Row5_5, ))): {.error: "Row5_5 ctors mismatch".}
when not ("ctors=1+20" in ssPlanDump((Row0_10, ))): {.error: "Row0_10 ctors mismatch".}

var r = script(@[], @[])
try:
  discard decode(r, DepRow)
  discard decode(r, DeepRow)
  discard decode(r, PlainRow)
  discard decode(r, Row10_0)
  discard decode(r, Row9_1)
  discard decode(r, Row8_2)
  discard decode(r, Row5_5)
  discard decode(r, Row0_10)
except SerdeFailure: discard
"""

  ExpectedCounts = [
    ("DepRow", 16), ("Part9", 2),
    ("DeepRow", 8), ("DeepMid", 4), ("DeepLeaf", 2),
    ("PlainRow", 4), ("PlainPart", 1),
    ("Row10_0", 1024), ("Row9_1", 512), ("Row8_2", 256), ("Row5_5", 32), ("Row0_10", 1),
    # P0 in Row9_1+Row8_2+Row5_5+Row0_10 => 8; P1 in Row8_2+Row5_5+Row0_10 => 6;
    # P2..P4 in Row5_5+Row0_10 => 4; P5..P9 in Row0_10 => 2.
    ("P0", 8), ("P1", 6), ("P2", 4), ("P3", 4), ("P4", 4),
    ("P5", 2), ("P6", 2), ("P7", 2), ("P8", 2), ("P9", 2)
  ]

var problem {.threadvar.}: string

proc fail(msg: string) {.raises, noreturn.} =
  problem = msg
  raise ErrorCode.ValueError

func shell(args: openArray[string]): string =
  result = ""
  for a in args:
    if result.len > 0: result.add ' '
    result.add quoteShellPosix(a)

func stripLineInfo(tok: string): string =
  var stop = tok.len
  for i, ch in tok:
    if ch in {'@', '~', '.'}:
      stop = i
      break
  result = tok.substr(0, stop - 1)

proc countConstructors(nifText: string; counts: var Table[string, int]) =
  var i = 0
  let n = nifText.len
  while i < n:
    let ch = nifText[i]
    if ch == '"':
      inc i
      while i < n:
        if nifText[i] == '\\' and i + 1 < n: i += 2
        elif nifText[i] == '"':
          inc i
          break
        else: inc i
      continue
    if ch == '(':
      inc i
      while i < n and nifText[i] in {' ', '\t', '\r', '\n'}: inc i
      let tagStart = i
      while i < n and nifText[i] notin {' ', '\t', '\r', '\n', '(', ')', '"'}: inc i
      let tag = stripLineInfo(nifText.substr(tagStart, i - 1))
      if tag == "oconstr":
        while i < n and nifText[i] in {' ', '\t', '\r', '\n'}: inc i
        if i < n and nifText[i] notin {'(', ')', '"'}:
          let symStart = i
          while i < n and nifText[i] notin {' ', '\t', '\r', '\n', '(', ')', '"'}: inc i
          let base = stripLineInfo(nifText.substr(symStart, i - 1))
          if base.len > 0:
            counts[base] = counts.getOrDefault(base) + 1
      continue
    inc i

proc mkTempDir(): string {.raises.} =
  let (output, code) = execCmdEx("mktemp -d")
  if code != 0: fail("FAIL: mktemp -d failed: " & output)
  result = output.strip()

proc main() {.raises.} =
  let root = absolutePath(getEnv("SERSIR", getCurrentDir()))
  let compiler = getEnv("NIMONY", "nimony")
  let tmp = mkTempDir()
  defer:
    if dirExists(tmp): removeDir(path(tmp))

  let srcFile = tmp / "ctor_parity.nim"
  let cacheDir = tmp / "cache"
  writeFile(srcFile, ParitySource)

  let cmd = shell([compiler, "--silentMake", "--path:" & (root / "src"),
    "--path:" & (root / "tests"), "--nimcache:" & cacheDir, "check", srcFile])
  let (output, code) = execCmdEx(cmd)
  if code != 0:
    fail("FAIL: ctor_parity compile failed:\n" & output)

  var counts = default(Table[string, int])
  for path in walkFiles(cacheDir / "*.s.nif"):
    countConstructors(readFile(path), counts)

  var mismatches: seq[string] = @[]
  for (name, want) in ExpectedCounts:
    let got = counts.getOrDefault(name)
    if got != want:
      mismatches.add name & ": expected " & $want & ", got " & $got

  if mismatches.len > 0:
    fail("FAIL: .s.nif constructor parity mismatch: " & mismatches.join(", "))

  echo "ctor parity OK: DepRow=16+2 DeepRow=8+6 PlainRow=4+1 Row10_0=1024+0 Row9_1=512+2 Row8_2=256+4 Row5_5=32+10 Row0_10=1+20"

try: main()
except ErrorCode as e:
  stderr.writeLine(if problem.len > 0: problem else: "FAIL: " & $e)
  quit(1)
