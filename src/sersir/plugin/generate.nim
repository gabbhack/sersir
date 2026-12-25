{.feature: "staticContracts".}
## Only the code skeleton goes through `parseStmt`. User identifiers, wire
## names, types and expressions are spliced as nodes, never as source text.
import plugins, nimparser
import std/[strutils, parseutils, algorithm, tables]
import binding
import schema
import markers, forwarding
from sersir/codecs import ssForwarder
import sersir/[layout, protocol, keys, keyplan, fields]

type Code = object
  base: int
  text: string
  bindings: Bindings
  slots: Pool[SlotId, tuple[node: NifCursor, depth: int, skeleton: bool]]
  locals: Table[string, SymId]
  scope: seq[tuple[name: string, previous: SymId]]
  inBody: bool

proc `=copy`(dest: var Code; src: Code) {.error.}
proc `=dup`(src: Code): Code {.error.}

# Every readable field has at least one spelling. Inferred choices also
# have a first branch and each branch exactly one selector (schema.nim).
proc head[T](xs: seq[T]): var T =
  if xs.len == 0: panic "empty schema list"
  result = xs[0]

func slot(c: var Code; n: NifCursor; depth = 0; skeleton = false): string =
  result = "ssNif" & $c.slots.nextId
  c.slots.add (node: n, depth: depth, skeleton: skeleton)

proc literal(c: var Code; value: string): string =
  var tree = createTree()
  tree.addStrLit value
  result = c.slot(snapshot(tree))

template indented(c: var Code; by: int; body: void) =
  block:
    let previous = c.base
    c.base += by
    defer: c.base = previous
    body

func line(c: var Code; indent: int; text: string) =
  c.text.add repeat(' ', c.base + indent)
  c.text.add text
  c.text.add '\n'

# These operations have fixed operand types. Emit Nimony primitives, not
# calls (including implicit [] / []= calls) or a copy of every overload of
# e.g. `==` at every use. Only the skeleton reaches this point; brackets on
# routines are generic applications, brackets on local arrays are indexing.
proc primitive(n: NifCursor; c: Code): NimonyExpr =
  if n.exprKind in {AtX, InfixX, PrefixX} and n.firstChild.kind == Ident:
    let op = n.firstChild.identText
    if n.exprKind == AtX:
      if c.inBody and c.locals.hasKey(op): return ArratX
    else:
      case op
      of "==": return EqX
      of "<": return LtX
      of "<=": return LeX
      of "not": return NotX
      of "and": return AndX
      of "or": return OrX
      else: discard
  result = NoExpr

proc slotId(name: string): SlotId =
  var offset = 0
  if parseInt(name, offset, 5) != name.len - 5: panic "invalid generated slot"
  result = SlotId(offset)

proc splice(dest: var NifBuilder; n: NifCursor; c: var Code; transparent = false) =
  if n.kind == Ident and n.identText.startsWith("ssNif"):
    let i = slotId(n.identText)
    let item = c.slots[i].node
    if c.slots[i].skeleton: dest.splice(item, c)
    else: dest.addSubtree item
  elif n.kind == Ident and c.inBody and c.locals.hasKey(n.identText):
    dest.addSymUse c.locals.getOrQuit(n.identText), n.info
  elif n.kind == Ident:
    # Bind only the skeleton. Preserve open lookup for adapter operations and
    # value codecs; never walk substituted user expressions as generated code.
    # A bound symbol alone still admits operations attached to a model
    # or adapter. Slot consumers take only library types (FieldSlot, etc.).
    template libraryCall(op: untyped) =
      dest.withTree CchoiceX, n.info:
        c.bindings.protect(dest, n.info)
        dest.bindSym op
    case n.identText
    of "true":
      dest.withTree TrueX, n.info: discard
    of "false":
      dest.withTree FalseX, n.info: discard
    of "declared": dest.bindSym "declared"
    of "typeof": dest.bindSym "typeof"
    of "is": dest.bindSym "is"
    of "typedesc": dest.bindSym "typedesc"
    of "CodecSite": dest.bindSym "CodecSite"
    of "ssWriteBody": dest.bindSym "ssWriteBody"
    of "ssReadBody": dest.bindSym "ssReadBody"
    of "ssForwarder":
      dest.withTree PragmaP, n.info: dest.bindSym "ssForwarder"
    of "ssHasMarker": libraryCall("ssHasMarker")
    of "ssForwarderMarker": dest.bindSym "ssForwarder"
    of "framedPresence": dest.bindSym "framedPresence"
    of "convertValue": libraryCall("convertValue")
    of "selfConversion": libraryCall("selfConversion")
    of "absentOnly": libraryCall("absentOnly")
    of "supplied": dest.bindSym "supplied"
    of "requireFields": dest.bindSym "requireFields"
    of "peekTag": dest.bindSym "peekTag"
    of "takeReady": dest.bindSym "takeReady"
    of "emptySlot": libraryCall("emptySlot")
    of "filled": libraryCall("filled")
    of "present": dest.bindSym "present"
    of "takeField": dest.bindSym "takeField"
    of "requireNamedWriter": libraryCall("requireNamedWriter")
    of "requireNamedReader": libraryCall("requireNamedReader")
    of "checkWriteMode": libraryCall("checkWriteMode")
    of "checkReadMode": libraryCall("checkReadMode")
    of "ignoreValue": libraryCall("ignoreValue")
    of "closeVariant": libraryCall("closeVariant")
    of "readVariant": libraryCall("readVariant")
    of "finishVariant": libraryCall("finishVariant")
    of "readTag": libraryCall("readTag")
    of "readContent": libraryCall("readContent")
    of "finishContent": libraryCall("finishContent")
    of "atPath": dest.bindSym "atPath"
    of "reject": dest.bindSym "reject"
    of "SerdeFailure": dest.bindSym "SerdeFailure"
    of "StaticField": dest.bindSym "StaticField"
    of "NamedSerializer": dest.bindSym "NamedSerializer"
    of "PositionalSerializer": dest.bindSym "PositionalSerializer"
    of "NamedDeserializer": dest.bindSym "NamedDeserializer"
    of "PositionalDeserializer": dest.bindSym "PositionalDeserializer"
    of "Skippable": dest.bindSym "Skippable"
    of "MatchedFields": dest.bindSym "MatchedFields"
    of "KeyPlanEntry": dest.bindSym "KeyPlanEntry"
    of "EmptyNames": dest.bindSym "EmptyNames"
    of "EmptyPlan": dest.bindSym "EmptyPlan"
    of "spellingHint": dest.bindSym "spellingHint"
    of "RecordPosition": dest.bindSym "RecordPosition"
    of "position": dest.bindSym "position"
    of "checkedSpelling": dest.bindSym "checkedSpelling"
    of "Serializer": dest.bindSym "Serializer"
    of "Deserializer": dest.bindSym "Deserializer"
    of "missingField": dest.bindSym "missingField"
    of "duplicateField": dest.bindSym "duplicateField"
    of "unknownField": dest.bindSym "unknownField"
    of "invalidValue": dest.bindSym "invalidValue"
    else: dest.addSubtree n
  elif n.exprKind == CmdX and n.firstChild.kind == Ident and n.firstChild.identText == "inc":
    var arg = n.firstChild
    skip arg
    dest.withTree IncS, n.info:
      dest.bindSym "int"
      dest.splice(arg, c)
  elif c.inBody and n.stmtKind in {LetS, VarS, ConstS}:
    # Only the skeleton declares locals. Each layout (and each repeated
    # constructor branch) gets fresh symbols, never identifiers in scope
    # while the compiler checks an annotation or expands a user template.
    let symbol = genSym()
    var item = n.firstChild
    let name = item.identText
    dest.openTree(n.tagId, n.info)
    dest.addSymDef symbol, item.info
    skip item
    while item.hasMore:
      dest.splice(item, c)
      skip item
    dest.closeTree()
    c.scope.add (name, c.locals.getOrDefault(name))
    c.locals[name] = symbol
  elif n.kind == TagLit:
    let op = primitive(n, c)
    if op != NoExpr:
      dest.withTree op, n.info:
        if op in {EqX, LtX, LeX}: dest.bindSym "int"
        var arg = n.firstChild
        if op != ArratX: skip arg
        while arg.hasMore:
          dest.splice(arg, c)
          skip arg
      return
    let mark = c.scope.len
    dest.openTree(n.tagId, n.info)
    for child in n.children: dest.splice(child, c, n.stmtKind == WhenS)
    # Branches get separate frames. `when` is transparent in Nim: e.g.
    # ssPositions, defined in a positional prefix, outlives that `when`.
    if not transparent and (n.stmtKind in {WhileS, BlockS} or n.otherKind in {OfU, ElifU, ElseU}):
      while c.scope.len > mark:
        let entry = c.scope.pop()
        if entry.previous == SymId(0): c.locals.del(entry.name)
        else: c.locals[entry.name] = entry.previous
    # A resolved constructor key is (kv symbol value [baseDepth]). Nimony
    # computes the depth itself only for keys that are still identifiers.
    if n.tagText == "kv" and n.firstChild.kind == Ident and n.firstChild.identText.startsWith("ssNif"):
      let i = slotId(n.firstChild.identText)
      if c.slots[i].depth > 0: dest.addIntLit c.slots[i].depth
    dest.closeTree()
  else: dest.addSubtree n

proc name(c: var Code; field: Field): string =
  var tree = createTree()
  if field.opts.owner != "": tree.addSymUse(field.decl.name.symId, field.decl.name.info)
  else: tree.addIdent field.name
  result = c.slot(snapshot(tree), if field.opts.owner != "": field.opts.depth else: 0)

proc hook(c: var Code; n: NifCursor; opts: Options; role: string): string =
  c.slot(c.bindings.hook(n, opts, role))

func gate(id: GateId; prefix = "ssGate"): string =
  if id == Shared: "true" else: prefix & $id

proc dot(tree: var NifBuilder; m: Layout; f: Field; root: SymId) =
  tree.withTree DotX, f.decl.name.info:
    if f.parent == RootRecord: tree.addSymUse(root, f.decl.name.info)
    else: tree.dot(m, m.records[f.parent].field, root = root)
    if f.opts.owner == "" and not (f.role == Payload and f.decl.exported.kind != DotToken):
      tree.addIdent f.name
    else:
      # Keep each private access tied to its own declaration and base depth.
      tree.addSymUse(f.decl.name.symId, f.decl.name.info)
      tree.addIntLit f.opts.depth
      if f.opts.owner != "": tree.addStrLit f.opts.owner

proc access(c: var Code; m: Layout; f: Field; root = "ssObj"): string =
  var tree = createTree()
  tree.dot(m, f, c.locals.getOrQuit(root))
  result = c.slot(snapshot(tree))

func tagPrefix(m: Layout): bool = m.choices.len != 0 and not m.namedOnly

proc select(c: var Code; choice: Choice; selector: string; indent: int; prefix = "ssGate") =
  c.line(indent, "case " & selector)
  for arm in choice.arms:
    var labels: seq[string] = @[]
    for label in arm.labels: labels.add c.slot(label)
    c.line(indent, "of " & labels.join(", ") & ": " & gate(arm.id, prefix) & " = true")

proc conversion(c: var Code; opts: Options; value: string; reading: bool): string =
  let fallible = if reading: opts.input.fallible else: opts.output.fallible
  let role = if reading: (if fallible: "tryFrom" else: "fromWire")
             else: (if fallible: "tryInto" else: "into")
  let op = c.hook((if reading: opts.input.hook else: opts.output.hook), opts, role)
  if fallible: result = op & "(" & value & ")"
  else: result = "convertValue(" & op & ")(" & value & ")"

proc guardConversion(c: var Code; expr, parent, label: string) =
  let msg = c.literal("sersir: model conversion cannot use itself as the wire type on " & label)
  c.line(2, "when selfConversion(typeof(" & expr & "), typeof(" & parent & "), selfConversion): {.error: " & msg & ".}")

proc convertedInput(c: var Code; opts: Options; unframed: bool): string =
  let typ = c.slot(c.bindings.wireType(opts))
  let input = "deserialize(ssReader, " & typ & ")"
  if unframed: c.guardConversion(input, "result", opts.label)
  c.conversion(opts, input, true)

proc convertedOutput(c: var Code; opts: Options; value: string; unframed: bool): string =
  let output = c.conversion(opts, value, false)
  if unframed: c.guardConversion(output, "ssObj", opts.label)
  "serialize(ssWriter, " & output & ")"

proc validateValue(c: var Code; opts: Options; value: string; indent: int) =
  if not opts.validator.hasMore: return
  let call = c.hook(opts.validator, opts, "validate") & "(" & value & ")"
  c.line(indent, call)

proc writeValue(c: var Code; m: Layout; f: Field; indent: int) =
  let v = c.access(m, f)
  c.validateValue(f.opts, v, indent)
  if f.opts.output.enabled:
    let call = c.convertedOutput(f.opts, v, m.transparent)
    c.line(indent, call)
  elif f.opts.codec.hasMore:
    let op = c.slot(c.bindings.codecOperation(f, "serialize"))
    let call = op & "(" & c.hook(f.opts.codec, f.opts, "deserWith") & ", " & v & ", ssWriter)"
    c.line(indent, call)
  elif f.opts.writer.hasMore:
    let call = c.hook(f.opts.writer, f.opts, "serializeWith") & "(" & v & ", ssWriter)"
    c.line(indent, call)
  else:
    let call = "serialize(ssWriter, " & v & ")"
    c.line(indent, call)

proc fieldKey(c: var Code; indent: int; index, key: string) =
  c.line(indent, "when not defined(sersirNoStaticField) and (typeof(ssWriter) is StaticField):")
  c.line(indent + 2, "ssWriter.writeStaticField(RecordPosition(" & index & "), " & key & ")")
  c.line(indent, "else:")
  c.line(indent + 2, "ssWriter.writeField(RecordPosition(" & index & "), " & key & ")")

proc writeTag(c: var Code; indent: int; tag, name: string) =
  c.line(indent, "atPath(" & tag & "):")
  c.fieldKey(indent + 2, "0", tag)
  c.line(indent + 2, "ssWriter.writeString(" & name & ")")

proc openVariant(c: var Code; index: LayoutId; name: string) =
  c.line(6, "when typeof(ssWriter) is NamedSerializer:")
  c.line(8, "ssWriter.beginRecord(1)")
  c.fieldKey(8, "0", name)
  c.line(6, "else: ssWriter.writeInt(" & $index & "'i64)")

proc writeRecord(c: var Code; m: Layout; tag = "") =
  if m.namedOnly: c.line(2, "requireNamedWriter(ssWriter)")
  for i in 0 ..< m.gates: c.line(2, "var " & gate(GateId(i+1)) & " = false")
  for choice in m.choices:
    if choice.native:
      c.select(choice, "ssObj", 2)
      continue
    template tagField: Field = m.fields[choice.tag]
    c.line(2, "if " & gate(tagField.gate) & ":")
    c.select(choice, c.access(m, tagField), 4)
    if m.tagPrefix:
      c.line(4, "when typeof(ssWriter) is PositionalSerializer:")
      c.line(6, "atPath(" & c.literal(tagField.output) & "):")
      c.writeValue(m, tagField, 8)
  # Static layouts need neither a counting pass nor runtime inclusion flags.
  var fixed = m.choices.len == 0
  let first = ord(tag != "")
  var width = first
  for f in m.fields:
    if f.opts.noWrite: continue
    if f.opts.predicate.hasMore: fixed = false
    inc width
  if fixed:
    c.line(2, "ssWriter.beginRecord(" & $width & ")")
    if first != 0: c.writeTag(2, tag, c.literal(m.wire))
    var index = first
    for i, f in m.fields:
      if f.opts.noWrite: continue
      let key = c.literal(f.output)
      c.line(2, "atPath(" & key & "):")
      c.fieldKey(4, $index, key)
      c.writeValue(m, f, 4)
      inc index
    c.line(2, "ssWriter.endRecord()")
    return
  c.line(2, "var ssCount = " & $first)
  for i, f in m.fields:
    if f.opts.noWrite: continue
    var includeIf = gate(f.gate)
    if m.tagPrefix and f.role == Discriminator: includeIf.add " and (typeof(ssWriter) is NamedSerializer)"
    if f.opts.predicate.hasMore:
      let pred = c.hook(f.opts.predicate, f.opts, "skipSerializeIf")
      let call = pred & "(" & c.access(m, f) & ")"
      includeIf.add " and not " & call
    c.line(2, "let ssWrite" & $i & " = " & includeIf)
    c.line(2, "if ssWrite" & $i & ": inc ssCount")
  c.line(2, "ssWriter.beginRecord(ssCount)")
  if first != 0: c.writeTag(2, tag, c.literal(m.wire))
  c.line(2, "var ssIndex = " & $first)
  for i, f in m.fields:
    if f.opts.noWrite: continue
    let key = c.literal(f.output)
    c.line(2, "if ssWrite" & $i & ":")
    c.line(4, "atPath(" & key & "):")
    c.fieldKey(6, "ssIndex", key)
    c.writeValue(m, f, 6)
    c.line(4, "inc ssIndex")
  c.line(2, "ssWriter.endRecord()")

proc cycleGuard(c: var Code; path: ForwardPath; m: Layout; writing: bool): string =
  # Probe only candidate cycles, in order. A custom overload ends the
  # proof; do not instantiate anything beyond it. No calls run at runtime.
  if path.steps.len == 0: return ""
  var receiver = default(NifCursor)
  var test = ""
  for f in path.steps:
    var call: string
    if writing:
      var access = createTree()
      access.withTree DotX, f.decl.name.info:
        if receiver.hasMore: access.addSubtree receiver
        else: access.addSymUse(c.locals.getOrQuit("ssObj"), f.decl.name.info)
        if f.owner == "": access.addIdent f.name
        else:
          access.addSymUse(f.decl.name.symId, f.decl.name.info)
          access.addIntLit f.depth
          access.addStrLit f.owner
      receiver = snapshot(access)
      call = "serialize(ssWriter, " & c.slot(receiver) & ")"
    else:
      call = "deserialize(ssReader, " & c.slot(f.decl.typ) & ")"
    test.add "(when ssHasMarker(" & call & ", ssForwarderMarker): "
  # Inspect the actual presence operation only when every codec forwards.
  # Lack of a framing promise means a present child could see the same token.
  if path.optional: test.add "not ssHasMarker(ssReader.readPresence(), framedPresence)"
  else: test.add "true"
  test.add repeat(" else: false)", path.steps.len)
  if path.optional: return test
  template first: ForwardStep = path.steps[0]
  let direction = if writing: "serialize" else: "deserialize"
  let msg = c.literal("sersir: transparent cannot forward to itself on " & first.label & " (" & direction & " cycle)")
  c.line(2, c.slot(parseStmt("when " & test & ": {.error: " & msg & ".}", first.decl.name.info), skeleton = true))
  result = ""

proc emitWriter(c: var Code; schema: Schema; path: ForwardPath) =
  if schema.opts.transparent:
    template m: Layout = schema.layouts[RootLayout]
    discard c.cycleGuard(path, m, true)
    c.writeValue(m, m.fields[schema.participant], 2)
    return
  if not schema.layouts[RootLayout].ctor.hasMore:
    c.writeRecord(schema.layouts[RootLayout])
    return
  # Match the resolved enum symbol. A binding pattern re-resolves the label
  # by name and fails if a client imports the type without its constructors.
  # Guard every payload read with the exact branch declaring the field.
  let tagged = schema.opts.tagging.kind in {InternalTag, AdjacentTag}
  if tagged: c.line(2, "requireNamedWriter(ssWriter)")
  c.line(2, "case ssObj")
  for index, m in schema.layouts:
    c.line(2, "of " & c.slot(m.ctor) & ":")
    if schema.opts.tagging.kind == InternalTag:
      c.indented(2):
        c.writeRecord(m, c.literal(schema.opts.tag))
      continue
    let name = c.literal(if tagged: schema.opts.content else: m.wire)
    if tagged:
      c.line(4, "ssWriter.beginRecord(2)")
      c.writeTag(4, c.literal(schema.opts.tag), c.literal(m.wire))
    c.line(4, "atPath(" & name & "):")
    if tagged: c.fieldKey(6, "1", name)
    else: c.openVariant(index, name)
    c.indented(4):
      c.writeRecord(m)
    if tagged: c.line(4, "ssWriter.endRecord()")
    else: c.line(6, "closeVariant(ssWriter)")

type Spelling = tuple[name: string, slot: FieldId]
func compareNames(a, b: Spelling): int = cmp(a.name, b.name)

func planTable(c: var Code; name: string; values: openArray[int]) =
  var items: seq[string] = @[]
  for x in values: items.add "KeyPlanEntry(" & $x & ")"
  c.line(2, "const " & name & " = [" & items.join(", ") & "]")

func plainIdentifier(key: string): bool =
  for ch in key:
    if ch notin {'a'..'z', 'A'..'Z', '0'..'9', '_', '-', '.'}: return false
  result = true

proc emitKeyTable(c: var Code; m: Layout): int =
  # Sort spellings, not slots. Keep aliases distinct for precise error paths.
  var entries: seq[Spelling] = @[]
  for i, f in m.fields:
    for key in f.inputs:
      entries.add (name: key, slot: i)
  if entries.len == 0: return 0
  entries.sort(compareNames)
  var literals: seq[string] = @[]
  var names: seq[string] = @[]
  var slots: seq[string] = @[]
  # The hint is independent of the wire index: resume after any matched
  # slot, even if a field was gated out, aliased or omitted by a predicate.
  var order = Pool[FieldId, string]()
  for f in m.fields: order.add "-1"
  for i, entry in entries:
    literals.add c.literal(entry.name)
    names.add entry.name
    slots.add $entry.slot
    if entry.name == m.fields[entry.slot].output and plainIdentifier(entry.name):
      order[entry.slot] = $int(SpellingId(i))
  c.line(2, "const ssNames = [" & literals.join(", ") & "]")
  c.line(2, "const ssSlots = [" & slots.join(", ") & "]")
  var following: seq[string] = @[]
  for field, hint in order:
    if int(field) > 0: following.add hint
  following.add "-1"
  c.line(2, "const ssOrder = [" & following.join(", ") & "]")
  c.line(2, "var ssExpected = spellingHint(" & order[FieldId(0)] & ")")
  c.planTable("ssLookup", makePlan(names))
  result = entries.len

proc emitKey(c: var Code; m: Layout; count, spellings: int; canSkip: bool) =
  let n = if m.tagPrefix: "ssCount" else: $count
  let names = if spellings != 0: "ssNames" else: "EmptyNames"
  let expected = if spellings != 0: "(when defined(sersirNoKeyHint): spellingHint(-1) else: ssExpected)" else: "spellingHint(-1)"
  let lookup = if spellings != 0: "ssLookup" else: "EmptyPlan"
  let skipExpr = if canSkip: "(not defined(sersirNoEarlySkip)) and (typeof(ssReader) is Skippable)" else: "false"
  c.line(4, "var ssSlot = -1")
  c.line(4, "var ssPath = \"\"")
  c.line(4, "when typeof(ssReader) is NamedDeserializer:")
  c.line(6, "when not defined(sersirNoMatchedFields) and (typeof(ssReader) is MatchedFields):")
  c.line(8, "const ssCanSkip = " & skipExpr)
  c.line(8, "case ssReader.nextMatchedField(RecordPosition(ssIndex), " & names & ", " & expected & ", " & lookup & ", ssCanSkip)")
  c.line(8, "of MatchEnd(): break")
  c.line(8, "of MatchSkipped():")
  c.line(10, "when ssCanSkip:")
  c.line(12, "inc ssIndex")
  c.line(12, "continue")
  c.line(10, "else:")
  c.line(12, "reject(invalidValue, \"unexpected skipped field\")")
  c.line(8, "of MatchUnknown(ssUnknown): ssPath = ssUnknown")
  c.line(8, "of MatchHit(ssId):")
  if spellings != 0:
    c.line(10, "let ssMatch = checkedSpelling(ssId, " & $spellings & ")")
    c.line(10, "ssSlot = ssSlots[ssMatch]")
    c.line(10, "when not defined(sersirNoKeyHint): ssExpected = spellingHint(ssOrder[ssSlot])")
    c.line(10, "ssPath = ssNames[ssMatch]")
  else:
    c.line(10, "discard checkedSpelling(ssId, 0)")
  c.line(6, "else:")
  c.line(8, "let ssKey = ssReader.nextField(RecordPosition(ssIndex), 0)")
  c.line(8, "case ssKey")
  c.line(8, "of NameEnd(): break")
  c.line(8, "of ByName(ssName):")
  c.line(10, "ssPath = ssName")
  if m.fields.len != 0:
    c.line(10, "case ssName")
    for i, f in m.fields:
      var keyNames: seq[string] = @[]
      for key in f.inputs: keyNames.add c.literal(key)
      c.line(10, "of " & keyNames.join(", ") & ": ssSlot = " & $i)
    c.line(10, "else: discard")
  c.line(4, "else:")
  c.line(6, "let ssKey = ssReader.nextField(RecordPosition(ssIndex), " & n & ")")
  c.line(6, "case ssKey")
  c.line(6, "of IndexEnd(): break")
  c.line(6, "of ByIndex(ssPosition):")
  if count == 0: c.line(8, "reject(unknownField, \"unexpected field index\")")
  else:
    c.line(8, "let ssNumber = position(ssPosition)")
    if m.tagPrefix:
      c.line(8, "if ssNumber < 0 or ssCount <= ssNumber: reject(unknownField, \"unknown field index\")")
      c.line(8, "let ssOrdinal = ssPositions[ssNumber]")
      c.line(8, "case ssOrdinal")
    else: c.line(8, "case ssNumber")
    var index = 0
    for i, f in m.fields:
      if f.opts.noRead: continue
      c.line(8, "of " & $index & ":")
      c.line(10, "ssSlot = " & $i)
      c.line(10, "ssPath = " & c.literal(head(f.inputs)))
      inc index
    c.line(8, "else: reject(unknownField, \"unknown field index\")")

func value(i: FieldId): string = "ssValue" & $i
func seen(i: FieldId): string = "present(" & value(i) & ")"
func ignored(i: FieldId): string = "ssIgnored" & $i

type
  # Only grouped scalars have a dense offset; a local has no group.
  Storage = object
    case grouped: bool
    of false: discard
    of true:
      group: GroupId
      offset: GroupOffset
  ReadPlan = object
    groups: Pool[GroupId, Pool[GroupOffset, FieldId]]
    case batch: bool
    of false: discard
    of true: locations: Pool[FieldId, Storage]

proc `=copy`(dest: var ReadPlan; src: ReadPlan) {.error.}
proc `=dup`(src: ReadPlan): ReadPlan {.error.}

proc scalarKey(t: NifCursor): string =
  # Compare closed builtin types only. Do not equate aliases by spelling,
  # drop foreign attributes, or move managed values out of array elements.
  if t.typeKind notin {IT, UT, FT, BoolT}: return ""
  result = t.tagText
  var bits = t.firstChild
  if bits.hasMore:
    if bits.kind != IntLit: return ""
    result.add $bits.intValue
    skip bits
    if bits.hasMore: return ""

proc plan(m: Layout): ReadPlan =
  result = ReadPlan(batch: false)
  if m.choices.len != 0 or m.fields.len < 16: return
  # Defaults for ignored keys run inline in the constructor, interspersed
  # with required-field checks. Nimony also orders multiple ancestors
  # differently inside a constructor. Keep both evaluation orders intact.
  for f in m.fields:
    if f.opts.noRead or f.opts.depth > 1: return
  result = ReadPlan(batch: true)
  var groups: seq[tuple[key: string, fields: Pool[GroupOffset, FieldId]]] = @[]
  for i, f in m.fields:
    result.locations.add Storage(grouped: false)
    if f.opts.reader.hasMore or f.opts.codec.hasMore or f.opts.input.enabled or f.opts.validator.hasMore: continue
    let key = scalarKey(f.decl.typ)
    if key == "": continue
    block assignGroup:
      for group in groups:
        if group.key == key:
          group.fields.add i
          break assignGroup
      var fields = default(Pool[GroupOffset, FieldId])
      fields.add i
      groups.add (key: key, fields: ensureMove(fields))
  for group in groups:
    if group.fields.len < 8: continue
    let id = result.groups.nextId
    for pos, index in group.fields:
      result.locations[index] = Storage(grouped: true, group: id, offset: pos)
    result.groups.add move(group.fields)

proc grouped(p: ReadPlan; i: FieldId): bool = p.batch and p.locations[i].grouped

proc storage(p: ReadPlan; i: FieldId): string =
  if not p.grouped(i): return value(i)
  let loc = p.locations[i]
  result = "ssGroup" & $loc.group & "[" & $loc.offset & "]"

func offsets(p: ReadPlan): string =
  var values: seq[string] = @[]
  for loc in p.locations: values.add(if loc.grouped: $loc.offset else: "0")
  result = values.join(", ")

proc readValue(c: var Code; f: Field; dest: string; indent: int; guard = "") =
  # A transparent value is always present. Read it directly into a typed
  # local, before evaluating defaults for excluded wrapper fields.
  let typ = c.slot(f.decl.typ)
  let slot = "filled[" & typ & "]("
  let direct = dest == ""
  let store = if direct: "let ssInner: " & typ & " = " else: dest & " = " & slot
  let close = if direct: "" else: ")"
  if f.opts.input.enabled:
    let expr = c.convertedInput(f.opts, direct)
    c.line(indent, store & expr & close)
  elif f.opts.codec.hasMore:
    let op = c.slot(c.bindings.codecOperation(f, "deserialize"))
    let expr = op & "(" & c.hook(f.opts.codec, f.opts, "deserWith") & ", ssReader)"
    c.line(indent, store & expr & close)
  elif f.opts.reader.hasMore:
    let hook = c.hook(f.opts.reader, f.opts, "deserializeWith")
    c.line(indent, store & hook & "(ssReader)" & close)
  else:
    let call = "deserialize(ssReader, " & typ & ")"
    if guard != "":
      c.line(indent, store & "(when " & guard & ": absentOnly(ssReader, " & typ & ") else: " & call & ")")
    else: c.line(indent, store & call & close)

proc readPrefix(c: var Code; m: Layout; count: int) =
  # Positional adapters need the exact active field count *before* opening
  # the payload. Prefix only the active selectors, in declaration order.
  c.line(2, "var ssCount = " & $count)
  c.line(2, "when typeof(ssReader) is PositionalDeserializer:")
  for i in 0 ..< m.gates: c.line(4, "var " & gate(GateId(i+1)) & " = false")
  for choice in m.choices:
    template f: Field = m.fields[choice.tag]
    let key = c.literal(head(f.inputs))
    c.line(4, "if " & gate(f.gate) & ":")
    c.line(6, "atPath(" & key & "):")
    c.readValue(f, value(choice.tag), 8)
    c.select(choice, "peekTag(" & value(choice.tag) & ", " & key & ")", 6)
  # Even a closed default(array) can call client default(int) for each element.
  c.line(4, "var ssPositions = [" & repeat("0, ", count) & "]")
  c.line(4, "ssCount = 0")
  var ordinal = 0
  for f in m.fields:
    if f.opts.noRead: continue
    if f.role != Discriminator:
      c.line(4, "if " & gate(f.gate) & ":")
      c.line(6, "ssPositions[ssCount] = " & $ordinal)
      c.line(6, "inc ssCount")
    inc ordinal

func keepSpelling(f: Field): bool =
  f.inputs.len > 1 and (f.opts.validator.hasMore or f.gate != Shared)

proc inputPath(c: var Code; f: Field; i: FieldId): string =
  if f.keepSpelling: "ssSpelling" & $i else: c.literal(head(f.inputs))

proc emitRead(c: var Code; schema: Schema; m: Layout; p: ReadPlan) =
  c.line(4, "atPath(ssPath):")
  # Four dense cases already trigger padded computed jumps on native x64.
  # Direct comparisons are cheaper on the small record fixtures; keep
  # switch dispatch for wide schemas.
  let small = m.fields.len <= 4
  if not small: c.line(6, "case ssSlot")
  for j, group in p.groups:
    var indices: seq[string] = @[]
    for index in group: indices.add $index
    c.line(6, "of " & indices.join(", ") & ":")
    let index = if group.len == m.fields.len: "ssSlot" else: "ssOffset[ssSlot]"
    let dest = "ssGroup" & $j & "[" & index & "]"
    c.line(8, "if present(" & dest & "): reject(duplicateField, \"duplicate field\")")
    c.readValue(m.fields[group[GroupOffset(0)]], dest, 8)
  for i, f in m.fields:
    if p.grouped(i): continue
    let present = if f.opts.noRead: ignored(i) else: seen(i)
    if small: c.line(6, (if i == FieldId(0): "if " else: "elif ") & "ssSlot == " & $i & ":")
    else: c.line(6, "of " & $i & ":")
    c.line(8, "if " & present & ": reject(duplicateField, \"duplicate field\")")
    if f.keepSpelling:
      c.line(8, "ssSpelling" & $i & " = ssPath")
    if f.opts.noRead:
      c.line(8, ignored(i) & " = true")
      c.line(8, "ignoreValue(ssReader)")
    else: c.readValue(f, value(i), 8)
  let indent = if m.fields.len == 0: 6 else: 8
  if m.fields.len != 0: c.line(6, "else:")
  if schema.opts.tagging.kind == InternalTag:
    c.line(indent, "case ssPath")
    c.line(indent, "of " & c.literal(schema.opts.tag) & ": reject(duplicateField, \"duplicate tag\")")
    c.line(indent, "else: discard")
  if schema.opts.extras.kind == ReportExtras:
    let callback = c.hook(schema.opts.extras.callback, schema.opts, "onUnknownKeys") & "(" & c.literal(schema.name) & ", ssPath)"
    c.line(indent, callback)
  if schema.opts.extras.kind == RejectExtras: c.line(indent, "reject(unknownField, \"unknown field\")")
  else: c.line(indent, "ignoreValue(ssReader)")
  c.line(4, "inc ssIndex")

proc fieldValue(c: var Code; f: Field; i: FieldId; indent: int; staged = ""): string =
  let v = if staged == "": value(i) else: staged
  if f.opts.hasDefault or f.opts.noRead:
    let typ = c.slot(f.decl.typ)
    let slot = "filled[" & typ & "]("
    var fallback = ""
    if f.opts.missing.kind != ExplicitDefault:
      fallback = c.slot(c.bindings.implicitDefault(f))
    else:
      fallback = c.slot(c.bindings.defaultExpr(f.opts.missing.expression, f.opts))
    # Ignored inputs keep just a presence bit. Construct their own default
    # only for the selected branch, never from the discarded wire value.
    if f.opts.noRead: return fallback
    c.line(indent, "if not present(" & v & "): " & v & " = " & slot & fallback & ")")
  if staged != "": return "takeReady(" & v & ")"
  result = "takeField(" & v & ", " & c.literal(head(f.inputs)) & ")"

proc infer(c: var Code; m: Layout; choice: Choice; indent: int): string =
  result = "ssBranch" & $head(choice.arms).id
  c.line(indent, "var " & result & " = -1")
  var fallback = Shared
  for arm in choice.arms:
    if arm.empty:
      fallback = arm.id
      continue
    var keys: seq[string] = @[]
    for i, f in m.fields:
      if f.gate == arm.id and not f.opts.noRead: keys.add seen(i)
    c.line(indent, "if " & keys.join(" or ") & ":")
    c.line(indent+2, "if 0 <= " & result & ": reject(invalidValue, \"ambiguous untagged record\")")
    c.line(indent+2, result & " = " & $arm.id)
  if fallback != Shared: c.line(indent, "if " & result & " == -1: " & result & " = " & $fallback)

proc arguments(c: var Code; m: Layout; items: Pool[FieldId, string]; active: seq[GateId]; parent: RecordId;
               fields: var seq[string]) =
  # Build only active records, directly in the enclosing constructor.
  for member in m.records[parent].members:
    case member
    of NestedRecord(i):
      template f: Field = m.records[i].field
      if f.gate notin active: continue
      var args: seq[string] = @[]
      c.arguments(m, items, active, i, args)
      fields.add c.name(f) & ": " & c.slot(f.decl.typ) & "(" & args.join(", ") & ")"
    of LeafField(i):
      if items[i] != "": fields.add c.name(m.fields[i]) & ": " & items[i]

proc finish(c: var Code; m: Layout; model: string; indent: int; items: Pool[FieldId, string];
            active: seq[GateId]; tags: seq[string]) =
  var fields = tags
  c.arguments(m, items, active, RootRecord, fields)
  c.line(indent, "result = " & model & "(" & fields.join(", ") & ")")
  # Inspect only constructed fields, including absent options and defaults.
  for i, f in m.fields:
    if f.gate notin active or not f.opts.validator.hasMore: continue
    let field = c.access(m, f, "result")
    if m.transparent: c.validateValue(f.opts, field, indent)
    else:
      c.line(indent, "atPath(" & c.inputPath(f, i) & "):")
      c.validateValue(f.opts, field, indent+2)

proc construct(c: var Code; m: Layout; model: string; indent: int; start: ChoiceId;
               active: seq[GateId]; tags: seq[string]; prepared: Pool[FieldId, string]) =
  # Select before constructing. A constant label is required when the
  # constructor also supplies branch members; never switch a live object.
  for i in int(start) ..< m.choices.len:
    template choice: Choice = m.choices[ChoiceId(i)]
    if choice.native:
      let selected = c.infer(m, choice, indent)
      c.line(indent, "case " & selected)
      for arm in choice.arms:
        c.line(indent, "of " & $arm.id & ":")
        c.construct(m, model & "." & c.slot(head(arm.labels)), indent+2, ChoiceId(i+1), active & @[arm.id], tags, prepared)
      c.line(indent, "else: reject(invalidValue, \"missing branch evidence\")")
      return
    template f: Field = m.fields[choice.tag]
    if f.gate notin active: continue
    let selector = if prepared.len != 0: prepared[choice.tag]
                   elif f.opts.untagged: c.infer(m, choice, indent)
                   else: c.fieldValue(f, choice.tag, indent)
    c.line(indent, "case " & selector)
    for arm in choice.arms:
      for label in arm.labels:
        let selected = c.slot(label)
        let test = if f.opts.untagged: $arm.id else: selected
        c.line(indent, "of " & test & ":")
        let tag = c.name(f) & ": " & selected
        c.construct(m, model, indent+2, ChoiceId(i+1), active & @[arm.id], tags & @[tag], prepared)
    if f.opts.untagged: c.line(indent, "else: reject(invalidValue, \"missing branch evidence\")")
    return
  var items = default(Pool[FieldId, string])
  for f in m.fields: items.add ""
  for i, f in m.fields:
    if prepared.len != 0:
      if f.gate in active and f.role != Discriminator: items[i] = prepared[i]
    elif f.gate notin active:
      if not f.opts.noRead:
        c.line(indent, "if " & seen(i) & ":")
        c.line(indent+2, "atPath(" & c.inputPath(f, i) & "): reject(invalidValue, \"inactive field\")")
    elif f.role != Discriminator:
      items[i] = c.fieldValue(f, i, indent)
  c.finish(m, model, indent, items, active, tags)

proc shareChecks(m: Layout): bool =
  # The direct tree is small for single selectors. Nested selectors may not
  # even exist at run time, so don't try to read them unconditionally.
  if m.choices.len < 2: return false
  var combinations = 1
  for choice in m.choices:
    if choice.native or m.fields[choice.tag].gate != Shared: return false
    if combinations < 8:
      var labels = 0
      for arm in choice.arms: labels += arm.labels.len
      combinations *= labels
  if combinations < 8: return false
  # As in plan(), ignored payloads and multiple ancestor levels require
  # the original order of evaluation inside a total constructor.
  for f in m.fields:
    if f.opts.depth > 1 or (f.role != Discriminator and f.opts.noRead): return false
  result = true

proc requireBatch(c: var Code; keys: seq[string]; checks: string) =
  if keys.len == 0: return
  c.line(2, "const ssRequired = [" & keys.join(", ") & "]")
  c.line(2, "requireFields(" & checks & ", ssRequired)")

proc constructIndependent(c: var Code; m: Layout; model: string) =
  # Share selection, inactive checks and defaults across all leaves. Select
  # every tag first; defaults and inactive checks follow declaration order.
  var ready, keys: seq[string] = @[]
  var items = default(Pool[FieldId, string])
  for f in m.fields: items.add ""
  for choice in m.choices:
    let i = choice.tag
    template f: Field = m.fields[i]
    let tag = "ssTag" & $i
    items[i] = tag
    for arm in choice.arms: c.line(2, "var " & gate(arm.id, "ssActive") & " = false")
    if f.opts.untagged:
      let inferred = c.infer(m, choice, 2)
      c.line(2, "let " & tag & " = " & inferred)
      c.line(2, "case " & tag)
      for arm in choice.arms:
        c.line(2, "of " & $arm.id & ": " & gate(arm.id, "ssActive") & " = true")
      c.line(2, "else: reject(invalidValue, \"missing branch evidence\")")
    else:
      let selector = c.fieldValue(f, i, 2)
      c.line(2, "let " & tag & " = " & selector)
      c.select(choice, tag, 2, "ssActive")
  for i, f in m.fields:
    if f.role == Discriminator: continue
    let active = gate(f.gate, "ssActive")
    let key = c.literal(head(f.inputs))
    if f.gate != Shared:
      c.line(2, "if not " & active & " and " & seen(i) & ":")
      c.line(4, "atPath(" & c.inputPath(f, i) & "): reject(invalidValue, \"inactive field\")")
    let conditional = f.gate != Shared and f.opts.hasDefault
    if conditional: c.line(2, "if " & active & ":")
    items[i] = c.fieldValue(f, i, (if conditional: 4 else: 2), value(i))
    let skip = if f.gate == Shared: "" else: "not " & active & " or "
    ready.add skip & "supplied(" & value(i) & ")"
    keys.add key
  c.requireBatch(keys, "[" & ready.join(", ") & "]")
  # Bind cheap scalars once, not once per leaf. An inactive slot supplies
  # only a typed zero to the local, never a field of the result. Do not
  # materialize placeholders for types that may own resources.
  for i, f in m.fields:
    if f.role == Discriminator or scalarKey(f.decl.typ) == "": continue
    let local = "ssScalar" & $i
    var expr = items[i]
    if f.gate != Shared:
      let zero = if f.decl.typ.typeKind == BoolT: "false" else: c.slot(f.decl.typ) & "(0)"
      expr = "(if " & gate(f.gate, "ssActive") & ": " & expr & " else: " & zero & ")"
    c.line(2, "let " & local & " = " & expr)
    items[i] = local
  # Keep total constructors: a runtime discriminator would invoke default(T)
  # even on a supplied value and still expand to a product of branches.
  c.construct(m, model, 2, ChoiceId(0), @[Shared], @[], items)

proc constructBatch(c: var Code; m: Layout; model: string; p: ReadPlan) =
  # Finish defaults first, then report the first missing key in declaration
  # order. A single raising edge replaces one per constructor argument.
  var names, present: seq[string] = @[]
  var fields = default(Pool[FieldId, string])
  let uniform = p.groups.len == 1 and p.groups[GroupId(0)].len == m.fields.len
  for i, f in m.fields:
    let v = p.storage(i)
    let item = c.fieldValue(f, i, 2, v)
    names.add c.literal(head(f.inputs))
    if not uniform: present.add "supplied(" & v & ")"
    fields.add item
  let checks = if uniform: "ssGroup0" else: "[" & present.join(", ") & "]"
  c.requireBatch(names, checks)
  c.finish(m, model, 2, fields, @[Shared], @[])

proc readRecord(c: var Code; schema: Schema; m: Layout; model: string) =
  if m.namedOnly: c.line(2, "requireNamedReader(ssReader)")
  var count = 0
  let p = plan(m)
  for j, group in p.groups:
    let typ = c.slot(m.fields[group[GroupOffset(0)]].decl.typ)
    # Do not let default(array) call client default(object) on a slot.
    let empty = "emptySlot(" & typ & "), "
    c.line(2, "var ssGroup" & $j & " = [" & repeat(empty, group.len) & "]")
  if p.groups.len > 0 and p.groups[GroupId(0)].len != m.fields.len:
    c.line(2, "const ssOffset = [" & p.offsets() & "]")
  for i, f in m.fields:
    if f.keepSpelling:
      c.line(2, "var ssSpelling" & $i & " = " & c.literal(head(f.inputs)))
    if f.opts.noRead:
      c.line(2, "var " & ignored(i) & " = false")
    else:
      if not p.grouped(i):
        c.line(2, "var " & value(i) & " = emptySlot(" & c.slot(f.decl.typ) & ")")
      inc count
  if m.tagPrefix: c.readPrefix(m, count)
  let internal = schema.opts.tagging.kind == InternalTag
  if internal:
    c.line(2, "var ssIndex = 1")
  else:
    c.line(2, "ssReader.openRecord()")
    c.line(2, "var ssIndex = 0")
  let spellings = c.emitKeyTable(m)
  c.line(2, "while true:")
  c.emitKey(m, count, spellings, not internal and schema.opts.extras.kind == IgnoreExtras)
  c.emitRead(schema, m, p)
  c.line(2, "ssReader.closeRecord()")
  if p.batch: c.constructBatch(m, model, p)
  elif m.shareChecks: c.constructIndependent(m, model)
  else: c.construct(m, model, 2, ChoiceId(0), @[Shared], @[], default(Pool[FieldId, string]))

proc emitReader(c: var Code; schema: Schema; path: ForwardPath) =
  let model = c.slot(schema.model)
  if schema.opts.transparent:
    template m: Layout = schema.layouts[RootLayout]
    let guard = c.cycleGuard(path, m, false)
    c.readValue(m.fields[schema.participant], "", 2, guard)
    var items = default(Pool[FieldId, string])
    for i, f in m.fields:
      if i == schema.participant: items.add "ssInner"
      else: items.add c.fieldValue(f, i, 2)
    c.finish(m, model, 2, items, @[Shared], @[])
    return
  if not schema.layouts[RootLayout].ctor.hasMore:
    c.readRecord(schema, schema.layouts[RootLayout], model)
    return
  var names = default(Pool[LayoutId, string])
  for m in schema.layouts: names.add c.literal(m.wire)
  let tagged = schema.opts.tagging.kind in {InternalTag, AdjacentTag}
  let adjacent = schema.opts.tagging.kind == AdjacentTag
  let tag = c.literal(schema.opts.tag)
  let content = c.literal(schema.opts.content)
  if tagged:
    c.line(2, "requireNamedReader(ssReader)")
    c.line(2, "case readTag(ssReader, " & tag & ", [" & names.join(", ") & "])")
  else: c.line(2, "case readVariant(ssReader, [" & names.join(", ") & "])")
  for index, m in schema.layouts:
    c.line(2, "of " & $index & ":")
    if adjacent: c.line(4, "readContent(ssReader, " & tag & ", " & content & ")")
    if adjacent or not tagged: c.line(4, "atPath(" & (if adjacent: content else: names[index]) & "):")
    let offset = if tagged and not adjacent: 2 else: 4
    c.indented(offset):
      let ctor = model & "." & c.slot(m.ctor)
      c.readRecord(schema, m, ctor)
    if adjacent: c.line(4, "finishContent(ssReader, " & tag & ", " & content & ")")
    elif not tagged: c.line(4, "finishVariant(ssReader, " & names[index] & ")")
  c.line(2, "else: reject(invalidValue, \"unknown variant\")")

proc generate*(dest: var NifBuilder; m: Schema; writing: bool; client: string; path: ForwardPath; adapter,
    value: SymId) =
  # Both entry points instantiate exactly one direction for a concrete model.
  var code = Code(inBody: true, base: -2, bindings: Bindings(client: client), locals: initTable[string, SymId]())
  code.locals[if writing: "ssWriter" else: "ssReader"] = adapter
  code.locals[if writing: "ssObj" else: "result"] = value
  if writing:
    code.line(2, "checkWriteMode(typeof(ssWriter))")
    for opts in m.validators: code.validateValue(opts, "ssObj", 2)
    if m.opts.output.enabled:
      code.line(2, code.convertedOutput(m.opts, "ssObj", true))
    else: code.emitWriter(m, path)
  else:
    code.line(2, "checkReadMode(typeof(ssReader))")
    if m.opts.input.enabled:
      code.line(2, "result = " & code.convertedInput(m.opts, true))
    else: code.emitReader(m, path)
    for opts in m.validators: code.validateValue(opts, "result", 2)
  var body = createTree()
  body.splice(parseStmt(code.text, m.location), code)
  dest.bindBody(code.bindings, snapshot(body))

proc guard(c: var Code; model: NifCursor; target, source: TypeDecl; refs: int;
    direction: string) {.raises: SchemaError.} =
  # Module-local compile-time declarations only. Use the resolved symbol, not
  # the unqualified type name. A family overlaps all its specializations, but
  # two concrete specializations do not overlap one another.
  proc key(name: NifCursor): string =
    result = ""
    for ch in name.symText: result.add toHex(ord(ch), 2)
  let prefix = "sersirRegistered" & direction & $refs & "Type"
  let exact = prefix & key(target.name)
  let family = prefix & key(source.name)
  let anyInstance = family & "Instance"
  var test = "declared(" & exact & ")"
  if source.isGeneric:
    test.add " or declared(" & (if target.isGeneric: anyInstance else: family) & ")"
  let msg = c.literal("sersir: duplicate " & direction & " registration for " & spelling(model))
  c.line(0, "when " & test & ": {.error: " & msg & ".}")
  c.line(0, "else:")
  c.line(2, "const " & exact & " = true")
  if target.genericHead.hasMore:
    c.line(2, "when not declared(" & anyInstance & "):")
    c.line(4, "const " & anyInstance & " = true")

proc register*(dest: var NifBuilder; arg: NifCursor; siteInfo: LineInfo; decl, target, source: TypeDecl;
               refs: int; writing, reading: bool) {.raises: SchemaError.} =
  # Explicit opt-in only declares overloads. Their bodies use the same typed
  # plugin as marked models, after Nimony has specialized all parameters.
  var c = default(Code)
  # An explicit derive is allowed to see the owner's private fields only
  # when invoked in the declaring source file. Instantiation may be elsewhere.
  let model = if arg.typeKind == RefT: arg.firstChild else: arg
  let here = siteInfo.filePath
  let local = here != "" and here == source.name.info.filePath
  # Reserve the empty site for the automatic (pragma-checked) entry point.
  let site = c.literal(if local: source.sourceModule else: "<external>")
  var modelName = c.slot(arg)
  if decl.isGeneric and refs != 0:
    # Constrain the object parameter; the signature itself supplies ref.
    var bound = createTree()
    bound.addSymUse(target.name.symId, model.info)
    modelName = c.slot(snapshot(bound))
  let typ = if decl.isGeneric: repeat("ref ", refs) & "ssModel" else: modelName
  let params = if decl.isGeneric: "; ssModel: " & modelName else: ""
  let body = " {.ssForwarder, raises: SerdeFailure.} ="
  if writing:
    c.guard(model, target, source, refs, "serialize")
    c.base = 2
    c.line(0, "proc serialize*[ssAdapter: Serializer" & params &
        "](ssWriter: var ssAdapter; ssObj: " & typ & ")" & body)
    c.line(2, "ssWriteBody((" & typ & ",), " & site & ", CodecSite[" & typ & "], (ssWriter, ssObj), (ssAdapter, ))")
    c.base = 0
  if reading:
    c.guard(model, target, source, refs, "deserialize")
    c.base = 2
    c.line(0, "proc deserialize*[ssAdapter: Deserializer" & params &
        "](ssReader: var ssAdapter; ssType: typedesc[" & typ & "]): " & typ & body)
    c.line(2, "ssReadBody((" & typ & ",), " & site & ", CodecSite[" & typ & "], (ssReader, result), (ssAdapter, ))")
    c.base = 0
  let code = parseStmt(c.text, model.info)
  if code.stmtKind == StmtsS:
    for item in code.children: dest.splice(item, c)
  else: dest.splice(code, c)
