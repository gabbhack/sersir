## Only the code skeleton goes through `parseStmt`. User identifiers, wire
## names, types and expressions are spliced as nodes, never as source text.
import plugins, nimparser
import std/[strutils, parseutils, algorithm]
import schema

type Code = object
  base: int
  text: string
  slots: seq[NifCursor]

proc slot(c: var Code; n: NifCursor): string =
  result = "ssNif" & $c.slots.len
  c.slots.add n

proc literal(c: var Code; value: string): string =
  var tree = createTree()
  tree.addStrLit value
  result = c.slot(snapshot(tree))

proc line(c: var Code; indent: int; text: string) =
  c.text.add repeat(' ', c.base + indent)
  c.text.add text
  c.text.add '\n'

proc splice(dest: var NifBuilder; n: NifCursor; c: Code) =
  if n.kind == Ident and n.identText.startsWith("ssNif"):
    var i = 0
    discard parseInt(n.identText, i, 5)
    dest.addSubtree c.slots[i]
  elif n.kind == TagLit:
    dest.openTree(n.tagId, n.info)
    for child in n.children: dest.splice(child, c)
    dest.closeTree()
  else: dest.addSubtree n

proc signature(c: var Code; m: Schema; writing: bool; branch = -1): string =
  var params = if writing: "ssAdapter: Serializer" else: "ssAdapter: Deserializer"
  var args: seq[string] = @[]
  for param in m.decl.typevars.children:
    let p = param.asLocal
    let name = c.slot(p.name)
    params.add "; " & name
    if p.typ.kind != DotToken: params.add ": " & c.slot(p.typ)
    args.add name
  let suffix = " {.untyped, raises: SerdeFailure.} ="
  result = c.slot(m.decl.name)
  if args.len != 0: result.add "[" & args.join(", ") & "]"
  if branch >= 0:
    var extra = ""
    for i, f in m.layouts[branch].fields:
      if f.payload: extra.add "; ssPayload" & $i & ": " & c.slot(f.decl.typ)
    c.line(0, "proc ssWriteBranch" & $branch & "[" & params & "](ssWriter: var ssAdapter; ssObj: " & result & extra & ")" & suffix)
  elif writing and m.layouts[0].ctor.hasMore:
    c.line(0, "proc serialize*[" & params & "](ssWriter: var ssAdapter; ssObj: " & result & ") {.raises: SerdeFailure.} =")
  elif writing:
    c.line(0, "proc serialize*[" & params & "](ssWriter: var ssAdapter; ssObj: " & result & ")" & suffix)
  else:
    c.line(0, "proc deserialize*[" & params & "](ssReader: var ssAdapter; ssType: typedesc[" & result & "]): " & result & suffix)

func gate(id: int): string =
  if id == 0: "true" else: "ssGate" & $id

proc access(c: var Code; f: Field; i: int): string =
  if f.payload: result = "ssPayload" & $i
  else: result = "ssObj." & c.slot(f.decl.name)

func tagPrefix(m: Layout): bool = m.choices.len != 0 and not m.namedOnly

proc select(c: var Code; choice: Choice; selector: string; indent: int) =
  c.line(indent, "case " & selector)
  for arm in choice.arms:
    var labels: seq[string] = @[]
    for label in arm.labels: labels.add c.slot(label)
    c.line(indent, "of " & labels.join(", ") & ": " & gate(arm.id) & " = true")

proc writeValue(c: var Code; f: Field; i, indent: int) =
  let v = c.access(f, i)
  if f.opts.codec.hasMore:
    c.line(indent, "serialize(" & c.slot(f.opts.codec) & ", " & v & ", ssWriter)")
  elif f.opts.writer.hasMore:
    c.line(indent, c.slot(f.opts.writer) & "(" & v & ", ssWriter)")
  else:
    c.line(indent, "serialize(ssWriter, " & v & ")")

proc writeRecord(c: var Code; m: Layout) =
  if m.namedOnly: c.line(2, "requireNamed(ssWriter)")
  for i in 1 .. m.gates: c.line(2, "var " & gate(i) & " = false")
  for choice in m.choices:
    let tag = m.fields[choice.tag]
    c.line(2, "if " & gate(tag.gate) & ":")
    c.select(choice, "ssObj." & c.slot(tag.decl.name), 4)
    if m.tagPrefix:
      c.line(4, "when not compiles(ssWriter.namedFields()):")
      c.line(6, "atPath(" & c.literal(tag.output) & "):")
      c.writeValue(tag, choice.tag, 8)
  # Static layouts need neither a counting pass nor runtime inclusion flags.
  var fixed = m.choices.len == 0
  var width = 0
  for f in m.fields:
    if f.opts.noWrite: continue
    if f.opts.predicate.hasMore: fixed = false
    inc width
  if fixed:
    c.line(2, "ssWriter.beginRecord(" & $width & ")")
    var index = 0
    for i, f in m.fields:
      if f.opts.noWrite: continue
      let key = c.literal(f.output)
      c.line(2, "atPath(" & key & "):")
      c.line(4, "ssWriter.writeField(" & $index & ", " & key & ")")
      c.writeValue(f, i, 4)
      inc index
    c.line(2, "ssWriter.endRecord()")
    return
  c.line(2, "var ssCount = 0")
  for i, f in m.fields:
    if f.opts.noWrite: continue
    var includeIf = gate(f.gate)
    if m.tagPrefix and f.discriminator: includeIf.add " and compiles(ssWriter.namedFields())"
    if f.opts.predicate.hasMore:
      let pred = c.slot(f.opts.predicate)
      includeIf.add " and not " & pred & "(" & c.access(f, i) & ")"
    c.line(2, "let ssWrite" & $i & " = " & includeIf)
    c.line(2, "if ssWrite" & $i & ": inc ssCount")
  c.line(2, "ssWriter.beginRecord(ssCount)")
  c.line(2, "var ssIndex = 0")
  for i, f in m.fields:
    if f.opts.noWrite: continue
    let key = c.literal(f.output)
    c.line(2, "if ssWrite" & $i & ":")
    c.line(4, "atPath(" & key & "):")
    c.line(6, "ssWriter.writeField(ssIndex, " & key & ")")
    c.writeValue(f, i, 6)
    c.line(4, "inc ssIndex")
  c.line(2, "ssWriter.endRecord()")

proc emitWriter(c: var Code; schema: Schema) =
  if not schema.layouts[0].ctor.hasMore:
    discard c.signature(schema, true)
    c.writeRecord(schema.layouts[0])
    return
  # Bind patterns here, not in an untyped generic at the client site. The
  # client may import only the enclosing model, not its branch names.
  for index, m in schema.layouts:
    discard c.signature(schema, true, index)
    let name = c.literal(m.wire)
    c.line(2, "atPath(" & name & "):")
    c.line(4, "openVariant(ssWriter, " & name & ", " & $index & ")")
    c.base = 2
    c.writeRecord(m)
    c.base = 0
    c.line(4, "closeVariant(ssWriter)")
  discard c.signature(schema, true)
  c.line(2, "case ssObj")
  for index, m in schema.layouts:
    var bindings: seq[string] = @[]
    for i, f in m.fields:
      if f.payload: bindings.add c.access(f, i)
    c.line(2, "of " & c.slot(m.ctor) & "(" & bindings.join(", ") & "):")
    let args = @["ssWriter", "ssObj"] & bindings
    c.line(4, "ssWriteBranch" & $index & "(" & args.join(", ") & ")")

type Spelling = tuple[name: string, slot: int]
func compareNames(a, b: Spelling): int = cmp(a.name, b.name)

proc emitKeyTable(c: var Code; m: Layout): bool =
  # Sort spellings, not slots. Keep aliases distinct for precise error paths.
  var entries: seq[Spelling] = @[]
  for i, f in m.fields:
    for key in f.inputs:
      let slot = if f.opts.noRead: -2 else: i
      entries.add (name: key, slot: slot)
  if entries.len == 0: return false
  entries.sort(compareNames)
  var literals: seq[string] = @[]
  var slots: seq[string] = @[]
  for entry in entries:
    literals.add c.literal(entry.name)
    slots.add $entry.slot
  c.line(2, "const ssNames = [" & literals.join(", ") & "]")
  c.line(2, "const ssSlots = [" & slots.join(", ") & "]")
  result = true

proc emitKey(c: var Code; m: Layout; count: int; hasTable: bool) =
  let n = if m.tagPrefix: "ssCount" else: $count
  c.line(4, "var ssSlot = -1")
  c.line(4, "var ssPath = \"\"")
  if hasTable:
    c.line(4, "when compiles(ssReader.nextKnownField(ssIndex, ssNames)):")
    c.line(6, "case ssReader.nextKnownField(ssIndex, ssNames)")
    c.line(6, "of NoField(): break")
    c.line(6, "of ByName(ssUnknown): ssPath = ssUnknown")
    c.line(6, "of ByIndex(ssNumber):")
    c.line(8, "if ssNumber < 0 or ssNumber >= ssNames.len: reject(invalidValue, \"invalid schema key index\")")
    c.line(8, "ssSlot = ssSlots[ssNumber]")
    c.line(8, "ssPath = ssNames[ssNumber]")
    c.line(4, "else:")
    c.base += 2
  c.line(4, "let ssKey = ssReader.nextField(ssIndex, " & n & ")")
  c.line(4, "case ssKey")
  c.line(4, "of NoField(): break")
  c.line(4, "of ByName(ssName):")
  c.line(6, "ssPath = ssName")
  if m.fields.len != 0:
    c.line(6, "case ssName")
    for i, f in m.fields:
      var names: seq[string] = @[]
      for key in f.inputs: names.add c.literal(key)
      let slot = if f.opts.noRead: -2 else: i
      c.line(6, "of " & names.join(", ") & ": ssSlot = " & $slot)
    c.line(6, "else: discard")
  c.line(4, "of ByIndex(ssNumber):")
  if count == 0: c.line(6, "reject(unknownField, \"unexpected field index\")")
  else:
    if m.tagPrefix:
      c.line(6, "var ssOrdinal = ssNumber")
      c.line(6, "when not compiles(ssReader.namedFields()):")
      c.line(8, "if ssNumber < 0 or ssNumber >= ssCount: reject(unknownField, \"unknown field index\")")
      c.line(8, "ssOrdinal = ssPositions[ssNumber]")
      c.line(6, "case ssOrdinal")
    else: c.line(6, "case ssNumber")
    var index = 0
    for i, f in m.fields:
      if f.opts.noRead: continue
      c.line(6, "of " & $index & ":")
      c.line(8, "ssSlot = " & $i)
      c.line(8, "ssPath = " & c.literal(f.inputs[0]))
      inc index
    c.line(6, "else: reject(unknownField, \"unknown field index\")")
  if hasTable: c.base -= 2

func value(i: int): string = "ssValue" & $i
func seen(i: int): string = "present(" & value(i) & ")"

proc readValue(c: var Code; f: Field; i, indent: int) =
  let store = value(i) & " = filled[" & c.slot(f.decl.typ) & "]("
  if f.opts.codec.hasMore:
    c.line(indent, store & "deserialize(" & c.slot(f.opts.codec) & ", ssReader))")
  elif f.opts.reader.hasMore:
    let hook = c.slot(f.opts.reader)
    let generic = hook & "[" & c.slot(f.decl.typ) & ", ssAdapter](ssReader)"
    c.line(indent, "when compiles(" & generic & "): " & store & generic & ")")
    c.line(indent, "else: " & store & hook & "(ssReader))")
  else:
    c.line(indent, store & "deserialize(ssReader, " & c.slot(f.decl.typ) & "))")

proc readPrefix(c: var Code; m: Layout; count: int) =
  # Positional adapters need the exact active field count *before* opening
  # the payload. Prefix only the active selectors, in declaration order.
  c.line(2, "var ssCount = " & $count)
  c.line(2, "when not compiles(ssReader.namedFields()):")
  for i in 1 .. m.gates: c.line(4, "var " & gate(i) & " = false")
  for choice in m.choices:
    let f = m.fields[choice.tag]
    let key = c.literal(f.inputs[0])
    c.line(4, "if " & gate(f.gate) & ":")
    c.line(6, "atPath(" & key & "):")
    c.readValue(f, choice.tag, 8)
    c.select(choice, "takeField(" & value(choice.tag) & ", " & key & ")", 6)
  c.line(4, "var ssPositions = default(array[" & $count & ", int])")
  c.line(4, "ssCount = 0")
  var ordinal = 0
  for f in m.fields:
    if f.opts.noRead: continue
    if not f.discriminator:
      c.line(4, "if " & gate(f.gate) & ":")
      c.line(6, "ssPositions[ssCount] = " & $ordinal)
      c.line(6, "inc ssCount")
    inc ordinal

proc emitRead(c: var Code; schema: Schema; m: Layout) =
  c.line(4, "atPath(ssPath):")
  c.line(6, "case ssSlot")
  for i, f in m.fields:
    if f.opts.noRead: continue
    c.line(6, "of " & $i & ":")
    c.line(8, "if " & seen(i) & ": reject(duplicateField, \"duplicate field\")")
    c.readValue(f, i, 8)
  c.line(6, "of -2: ignoreValue(ssReader)")
  c.line(6, "else:")
  if schema.opts.unknown.hasMore:
    c.line(8, c.slot(schema.opts.unknown) & "(" & c.literal(schema.name) & ", ssPath)")
  c.line(8, "ignoreValue(ssReader)")
  c.line(4, "inc ssIndex")

proc fieldValue(c: var Code; f: Field; i, indent: int): string =
  if f.opts.hasDefault or f.opts.noRead:
    let typ = c.slot(f.decl.typ)
    let store = value(i) & " = filled[" & c.slot(f.decl.typ) & "]("
    c.line(indent, "if not " & seen(i) & ":")
    if not f.opts.fallback.hasMore:
      c.line(indent+2, store & "default(" & typ & "))")
    else:
      let provider = c.slot(f.opts.fallback)
      if f.opts.fallback.kind == Ident:
        let generic = provider & "[" & typ & "]()"
        c.line(indent+2, "when compiles(" & generic & "): " & store & generic & ")")
        c.line(indent+2, "else: " & store & provider & ")")
      else: c.line(indent+2, store & provider & ")")
  result = "takeField(" & value(i) & ", " & c.literal(f.inputs[0]) & ")"

proc infer(c: var Code; m: Layout; choice: Choice; indent: int): string =
  result = "ssBranch" & $choice.tag
  c.line(indent, "var " & result & " = -1")
  var fallback = -1
  for arm in choice.arms:
    if arm.empty:
      fallback = arm.id
      continue
    var keys: seq[string] = @[]
    for i, f in m.fields:
      if f.gate == arm.id and not f.opts.noRead: keys.add seen(i)
    c.line(indent, "if " & keys.join(" or ") & ":")
    c.line(indent+2, "if " & result & " >= 0: reject(invalidValue, \"ambiguous untagged record\")")
    c.line(indent+2, result & " = " & $arm.id)
  if fallback != -1: c.line(indent, "if " & result & " == -1: " & result & " = " & $fallback)

proc construct(c: var Code; m: Layout; model: string; indent, start: int;
               active: seq[int]; tags: seq[string]) =
  # Select before constructing. A constant label is required when the
  # constructor also supplies branch members; never switch a live object.
  for i in start ..< m.choices.len:
    let choice = m.choices[i]
    let f = m.fields[choice.tag]
    if f.gate notin active: continue
    let selector = if f.opts.untagged: c.infer(m, choice, indent)
                   else: c.fieldValue(f, choice.tag, indent)
    c.line(indent, "case " & selector)
    for arm in choice.arms:
      for label in arm.labels:
        let selected = c.slot(label)
        let test = if f.opts.untagged: $arm.id else: selected
        c.line(indent, "of " & test & ":")
        let tag = c.slot(f.decl.name) & ": " & selected
        c.construct(m, model, indent+2, i+1, active & @[arm.id], tags & @[tag])
    if f.opts.untagged: c.line(indent, "else: reject(invalidValue, \"missing branch evidence\")")
    return
  var fields = tags
  for i, f in m.fields:
    if f.gate notin active:
      if not f.opts.noRead:
        c.line(indent, "if " & seen(i) & ":")
        c.line(indent+2, "atPath(" & c.literal(f.inputs[0]) & "): reject(invalidValue, \"inactive field\")")
    elif not f.discriminator:
      let item = c.fieldValue(f, i, indent)
      fields.add c.slot(f.decl.name) & ": " & item
  c.line(indent, "result = " & model & "(" & fields.join(", ") & ")")

proc readRecord(c: var Code; schema: Schema; m: Layout; model: string) =
  if m.namedOnly: c.line(2, "requireNamed(ssReader)")
  var count = 0
  for i, f in m.fields:
    if f.opts.untagged: continue
    c.line(2, "var " & value(i) & " = emptySlot(" & c.slot(f.decl.typ) & ")")
    if not f.opts.noRead: inc count
  if m.tagPrefix: c.readPrefix(m, count)
  c.line(2, "ssReader.openRecord()")
  c.line(2, "var ssIndex = 0")
  let hasTable = c.emitKeyTable(m)
  c.line(2, "while true:")
  c.emitKey(m, count, hasTable)
  c.emitRead(schema, m)
  c.line(2, "ssReader.closeRecord()")
  c.construct(m, model, 2, 0, @[0], @[])

proc emitReader(c: var Code; schema: Schema) =
  let model = c.signature(schema, false)
  if not schema.layouts[0].ctor.hasMore:
    c.readRecord(schema, schema.layouts[0], model)
    return
  var names: seq[string] = @[]
  for m in schema.layouts: names.add c.literal(m.wire)
  c.line(2, "case readVariant(ssReader, [" & names.join(", ") & "])")
  for index, m in schema.layouts:
    c.line(2, "of " & $index & ":")
    c.line(4, "atPath(" & names[index] & "):")
    c.base = 4
    let ctor = model & "." & c.slot(m.ctor)
    c.readRecord(schema, m, ctor)
    c.base = 0
    c.line(4, "finishVariant(ssReader, " & names[index] & ")")
  c.line(2, "else: reject(invalidValue, \"unknown variant\")")

proc generate*(dest: var NifBuilder; m: Schema) =
  if m.layouts.len == 0: return
  var code = default(Code)
  code.emitWriter(m)
  code.emitReader(m)
  let parsed = parseStmt(code.text, m.decl.name.info)
  if parsed.stmtKind != StmtsS: dest.addSubtree parsed
  else:
    for stmt in parsed.children: dest.splice(stmt, code)
