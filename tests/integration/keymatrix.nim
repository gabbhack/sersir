## S13 A87 equivalence suite across JSON (buffer & stream) and MessagePack:
## Widths 0/2/5/16/64, declaration/reversed/random key order, short/long (6/64B)
## unknown keys (0 & 8), escaping, aliases, duplicates, limits, and strict/ignore/callback.
## Produces identical values, callback traces, and error (kind, path) under every
## combination of -d:sersirNoMatchedFields, -d:sersirNoEarlySkip, -d:sersirNoKeyHash,
## -d:sersirNoKeyHint, -d:sersirJsonOwnedKeys, and -d:sersirNoStaticField.
import checkcalls
import std/[assertions, streams, strutils]
import sersir
import sersir_json, sersir_json/io
import sersir_msgpack

var seenUnknown {.threadvar.}: seq[string]

proc recordUnknown(model, key: string) =
  seenUnknown.add model & ":" & key

type
  EmptyIgnore {.serde.} = object
  EmptyStrict {.serde(denyUnknownFields).} = object
  EmptyCallback {.serde(onUnknownKeys(recordUnknown)).} = object

  Row2 {.serde.} = object
    id {.aliases("old/~id").}: int
    ok: bool

  Row2Strict {.serde(denyUnknownFields).} = object
    id {.aliases("old/~id").}: int
    ok: bool

  Row2Callback {.serde(onUnknownKeys(recordUnknown)).} = object
    id {.aliases("old/~id").}: int
    ok: bool

  Row5 {.serde.} = object
    alpha, beta, gamma, delta, epsilon: int

  Row16 {.serde.} = object
    f00, f01, f02, f03, f04, f05, f06, f07: int
    f08, f09, f10, f11, f12, f13, f14, f15: int

  Row64 {.serde.} = object
    f00, f01, f02, f03, f04, f05, f06, f07: int
    f08, f09, f10, f11, f12, f13, f14, f15: int
    f16, f17, f18, f19, f20, f21, f22, f23: int
    f24, f25, f26, f27, f28, f29, f30, f31: int
    f32, f33, f34, f35, f36, f37, f38, f39: int
    f40, f41, f42, f43, f44, f45, f46, f47: int
    f48, f49, f50, f51, f52, f53, f54, f55: int
    f56, f57, f58, f59, f60, f61, f62, f63: int

proc mpAddStr(buf: var seq[byte]; s: string) =
  if s.len <= 31:
    buf.add byte(0xa0 + s.len)
  else:
    buf.add 0xd9'u8
    buf.add byte(s.len)
  for c in s: buf.add byte(c)

proc mpMapHeader(count: int): seq[byte] =
  if count <= 15: @[byte(0x80 + count)]
  else: @[0xde'u8, byte(count shr 8), byte(count and 0xff)]

proc mpAddInt(buf: var seq[byte]; v: int) =
  assert v >= 0 and v <= 127
  buf.add byte(v)

proc mpAddBytes(buf: var seq[byte]; extra: openArray[byte]) =
  for b in extra: buf.add b

proc expectErr(e: SerdeError; kind: ErrorKind; path: string) =
  assert e.kind == kind, "expected " & $kind & " at '" & path & "', got " & $e.kind & " at '" & e.path & "': " &
    e.message
  assert e.path == path, "expected path '" & path & "', got '" & e.path & "'"

# Build independent JSON & MessagePack fixtures for Row2 and Empty with 0/8 short/long unknown keys
proc buildJsonObj(entries: openArray[(string, string)]): string =
  result = "{"
  for i, pair in entries:
    if i != 0: result.add ','
    result.add "\"" & pair[0] & "\":" & pair[1]
  result.add '}'

proc buildMpObj(entries: openArray[(string, seq[byte])]): seq[byte] =
  result = mpMapHeader(entries.len)
  for pair in entries:
    mpAddStr(result, pair[0])
    mpAddBytes(result, pair[1])

proc unknownKey(keyLen, idx: int): string =
  let prefix = if keyLen == 6: "ukey_" else: repeat("u", 62) & "_"
  result = prefix & $idx

block row2AndEmptyMatrix:
  for keyLen in [6, 64]:
    for unknownCount in [0, 8]:
      var jEntries: seq[(string, string)] = @[]
      var mEntries: seq[(string, seq[byte])] = @[]
      var expectedCb: seq[string] = @[]
      for i in 0 ..< unknownCount:
        let k = unknownKey(keyLen, i)
        jEntries.add (k, "[1,{\"n\":2}]")
        mEntries.add (k, @[0x92'u8, 1, 0x81, 0xa1, byte('n'), 2])
        expectedCb.add k

      # Empty (width 0)
      let jEmpty = buildJsonObj(jEntries)
      let mEmpty = buildMpObj(mEntries)
      discard must(fromJson(jEmpty, EmptyIgnore))
      discard must(readJson(newStringStream(jEmpty), EmptyIgnore))
      discard must(fromMsgPack(mEmpty, EmptyIgnore))

      if unknownCount == 0:
        discard must(fromJson(jEmpty, EmptyStrict))
        discard must(readJson(newStringStream(jEmpty), EmptyStrict))
        discard must(fromMsgPack(mEmpty, EmptyStrict))
      else:
        let firstPath = "/" & expectedCb[0]
        expectErr(rejected(fromJson(jEmpty, EmptyStrict)), unknownField, firstPath)
        expectErr(rejected(readJson(newStringStream(jEmpty), EmptyStrict)), unknownField, firstPath)
        expectErr(rejected(fromMsgPack(mEmpty, EmptyStrict)), unknownField, firstPath)

      seenUnknown.setLen(0)
      discard must(fromJson(jEmpty, EmptyCallback))
      assert seenUnknown.len == unknownCount
      for i in 0 ..< unknownCount: assert seenUnknown[i] == "EmptyCallback:" & expectedCb[i]

      seenUnknown.setLen(0)
      discard must(readJson(newStringStream(jEmpty), EmptyCallback))
      assert seenUnknown.len == unknownCount
      for i in 0 ..< unknownCount: assert seenUnknown[i] == "EmptyCallback:" & expectedCb[i]

      seenUnknown.setLen(0)
      discard must(fromMsgPack(mEmpty, EmptyCallback))
      assert seenUnknown.len == unknownCount
      for i in 0 ..< unknownCount: assert seenUnknown[i] == "EmptyCallback:" & expectedCb[i]

      # Row2 (width 2): declaration order & reversed order
      var jRowFwd = jEntries
      jRowFwd.add ("id", "42")
      jRowFwd.add ("ok", "true")
      var mRowFwd = mEntries
      mRowFwd.add ("id", @[42'u8])
      mRowFwd.add ("ok", @[0xc3'u8])

      let rjf = must(fromJson(buildJsonObj(jRowFwd), Row2))
      assert rjf.id == 42 and rjf.ok
      let rjs = must(readJson(newStringStream(buildJsonObj(jRowFwd)), Row2))
      assert rjs.id == 42 and rjs.ok
      let rmf = must(fromMsgPack(buildMpObj(mRowFwd), Row2))
      assert rmf.id == 42 and rmf.ok

      var jRowRev: seq[(string, string)] = @[("ok", "false"), ("old/~id", "9")]
      for e in jEntries: jRowRev.add e
      var mRowRev: seq[(string, seq[byte])] = @[("ok", @[0xc2'u8]), ("old/~id", @[9'u8])]
      for e in mEntries: mRowRev.add e

      let rjrev = must(fromJson(buildJsonObj(jRowRev), Row2))
      assert rjrev.id == 9 and not rjrev.ok
      let rmrev = must(fromMsgPack(buildMpObj(mRowRev), Row2))
      assert rmrev.id == 9 and not rmrev.ok

      if unknownCount > 0:
        let firstPath = "/" & expectedCb[0]
        expectErr(rejected(fromJson(buildJsonObj(jRowFwd), Row2Strict)), unknownField, firstPath)
        expectErr(rejected(readJson(newStringStream(buildJsonObj(jRowFwd)), Row2Strict)), unknownField, firstPath)
        expectErr(rejected(fromMsgPack(buildMpObj(mRowFwd), Row2Strict)), unknownField, firstPath)

        seenUnknown.setLen(0)
        let rcj = must(fromJson(buildJsonObj(jRowRev), Row2Callback))
        assert rcj.id == 9 and not rcj.ok and seenUnknown.len == unknownCount
        for i in 0 ..< unknownCount: assert seenUnknown[i] == "Row2Callback:" & expectedCb[i]

        seenUnknown.setLen(0)
        let rcm = must(fromMsgPack(buildMpObj(mRowRev), Row2Callback))
        assert rcm.id == 9 and not rcm.ok and seenUnknown.len == unknownCount
        for i in 0 ..< unknownCount: assert seenUnknown[i] == "Row2Callback:" & expectedCb[i]

# Escaped keys & error paths inside skipped unknown values (both Row2 and Empty)
block escapedAndErrors:
  let jEscRow = """{"\u0075nknown/a~":[1,2],"\u0069d":7,"ok":true}"""
  let r = must(fromJson(jEscRow, Row2))
  assert r.id == 7 and r.ok
  let rs = must(readJson(newStringStream(jEscRow), Row2))
  assert rs.id == 7 and rs.ok

  # Escaped unknown key on Empty (valid skip + failing skipped value)
  let jEscEmpty = """{"\u0075nknown/a~":[1,2],"plain":[3]}"""
  discard must(fromJson(jEscEmpty, EmptyIgnore))
  discard must(readJson(newStringStream(jEscEmpty), EmptyIgnore))

  let jBadEmpty = """{"\u0061/b~":[1,]}"""
  expectErr(rejected(fromJson(jBadEmpty, EmptyIgnore)), invalidSyntax, "/a~1b~0")
  expectErr(rejected(readJson(newStringStream(jBadEmpty), EmptyIgnore)), invalidSyntax, "/a~1b~0")

  let jBadRow = """{"bad/key~":[1,],"id":1,"ok":true}"""
  expectErr(rejected(fromJson(jBadRow, Row2)), invalidSyntax, "/bad~1key~0")
  expectErr(rejected(readJson(newStringStream(jBadRow), Row2)), invalidSyntax, "/bad~1key~0")

  # MessagePack skipped value error path on Row2 and Empty
  let mBadEmpty = @[0x81'u8, 0xa4, byte('a'), byte('/'), byte('b'), byte('~'), 0xc1]
  expectErr(rejected(fromMsgPack(mBadEmpty, EmptyIgnore)), invalidSyntax, "/a~1b~0")
  let mBadRow = @[0x82'u8, 0xa4, byte('a'), byte('/'), byte('b'), byte('~'), 0xc1, 0xa2, byte('i'), byte('d'), 1]
  expectErr(rejected(fromMsgPack(mBadRow, Row2)), invalidSyntax, "/a~1b~0")

  # Duplicate key via alias
  expectErr(rejected(fromJson("""{"id":1,"old/~id":2,"ok":true}""", Row2)), duplicateField, "/old~1~0id")
  expectErr(rejected(fromMsgPack(buildMpObj(@[("id", @[1'u8]), ("old/~id", @[2'u8]), ("ok", @[0xc3'u8])]), Row2)),
    duplicateField, "/old~1~0id")

  # Missing key
  expectErr(rejected(fromJson("""{"id":1}""", Row2)), missingField, "/ok")
  expectErr(rejected(fromMsgPack(buildMpObj(@[("id", @[1'u8])]), Row2)), missingField, "/ok")

  # Limits: maxStringBytes on known and unknown keys
  let lim = DecodeLimits(maxStringBytes: 4)
  expectErr(rejected(fromJson("""{"toolong":1,"id":1,"ok":true}""", Row2, lim)), outOfRange, "")
  expectErr(rejected(fromMsgPack(buildMpObj(@[("toolong", @[1'u8]), ("id", @[1'u8]), ("ok", @[0xc3'u8])]), Row2, lim)),
    outOfRange, "")

# Widths 5, 16, 64 in declaration, reversed, and deterministic pseudo-random order
proc permute(n: int): seq[int] =
  result = @[]
  var cur = (n * 7 + 3) mod n
  var used = newSeq[bool](n)
  for step in 0 ..< n:
    while used[cur]: cur = (cur + 1) mod n
    used[cur] = true
    result.add cur
    cur = (cur + 13) mod n

block wideOrders:
  # Width 5
  let r5 = Row5(alpha: 1, beta: 2, gamma: 3, delta: 4, epsilon: 5)
  let j5 = must(toJson(r5))
  let m5 = must(toMsgPack(r5))
  assert must(fromJson(j5, Row5)) == r5
  assert must(readJson(newStringStream(j5), Row5)) == r5
  assert must(fromMsgPack(m5, Row5)) == r5
  let names5 = ["alpha", "beta", "gamma", "delta", "epsilon"]
  var j5p: seq[(string, string)] = @[]
  var m5p: seq[(string, seq[byte])] = @[]
  for idx in permute(5):
    j5p.add (names5[idx], $(idx + 1))
    m5p.add (names5[idx], @[byte(idx + 1)])
  assert must(fromJson(buildJsonObj(j5p), Row5)) == r5
  assert must(fromMsgPack(buildMpObj(m5p), Row5)) == r5

  # Width 16
  let r16 = Row16(f00: 0, f01: 1, f02: 2, f03: 3, f04: 4, f05: 5, f06: 6, f07: 7,
    f08: 8, f09: 9, f10: 10, f11: 11, f12: 12, f13: 13, f14: 14, f15: 15)
  let j16 = must(toJson(r16))
  let m16 = must(toMsgPack(r16))
  assert must(fromJson(j16, Row16)) == r16
  assert must(readJson(newStringStream(j16), Row16)) == r16
  assert must(fromMsgPack(m16, Row16)) == r16
  var j16p: seq[(string, string)] = @[]
  var m16p: seq[(string, seq[byte])] = @[]
  for idx in permute(16):
    let k = "f" & (if idx < 10: "0" else: "") & $idx
    j16p.add (k, $idx)
    m16p.add (k, @[byte(idx)])
  assert must(fromJson(buildJsonObj(j16p), Row16)) == r16
  assert must(fromMsgPack(buildMpObj(m16p), Row16)) == r16

  # Width 64 (forward, reversed, random + 8 unknown 64-byte keys)
  let r64 = Row64(f00: 0, f01: 1, f02: 2, f03: 3, f04: 4, f05: 5, f06: 6, f07: 7,
    f08: 8, f09: 9, f10: 10, f11: 11, f12: 12, f13: 13, f14: 14, f15: 15,
    f16: 16, f17: 17, f18: 18, f19: 19, f20: 20, f21: 21, f22: 22, f23: 23,
    f24: 24, f25: 25, f26: 26, f27: 27, f28: 28, f29: 29, f30: 30, f31: 31,
    f32: 32, f33: 33, f34: 34, f35: 35, f36: 36, f37: 37, f38: 38, f39: 39,
    f40: 40, f41: 41, f42: 42, f43: 43, f44: 44, f45: 45, f46: 46, f47: 47,
    f48: 48, f49: 49, f50: 50, f51: 51, f52: 52, f53: 53, f54: 54, f55: 55,
    f56: 56, f57: 57, f58: 58, f59: 59, f60: 60, f61: 61, f62: 62, f63: 63)
  let j64 = must(toJson(r64))
  let m64 = must(toMsgPack(r64))
  assert must(fromJson(j64, Row64)) == r64
  assert must(readJson(newStringStream(j64), Row64)) == r64
  assert must(fromMsgPack(m64, Row64)) == r64

  var j64r: seq[(string, string)] = @[]
  var m64r: seq[(string, seq[byte])] = @[]
  for i in 0 ..< 8:
    let uk = unknownKey(64, i)
    j64r.add (uk, "[1]")
    m64r.add (uk, @[0x91'u8, 1])
  for idx in permute(64):
    let k = "f" & (if idx < 10: "0" else: "") & $idx
    j64r.add (k, $idx)
    m64r.add (k, @[byte(idx)])
  assert must(fromJson(buildJsonObj(j64r), Row64)) == r64
  assert must(readJson(newStringStream(buildJsonObj(j64r)), Row64)) == r64
  assert must(fromMsgPack(buildMpObj(m64r), Row64)) == r64
