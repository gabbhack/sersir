{.feature: "staticContracts".}
## Only the code skeleton goes through `parseStmt`. User identifiers, wire
## names, types and expressions are spliced as nodes, never as source text.
import plugins, nimparser
import std/[strutils, parseutils, algorithm, tables]
import binding
import schema, plan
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
    of "supplied": libraryCall("supplied")
    of "requireFields": libraryCall("requireFields")
    of "requireWidth": libraryCall("requireWidth")
    of "selectBranch": libraryCall("selectBranch")
    of "fallbackBranch": libraryCall("fallbackBranch")
    of "peekTag": libraryCall("peekTag")
    of "takeReady": libraryCall("takeReady")
    of "emptySlot": libraryCall("emptySlot")
    of "filled": libraryCall("filled")
    of "present": libraryCall("present")
    of "takeField": libraryCall("takeField")
    of "emptyOption": libraryCall("emptyOption")
    of "isSomeOption": libraryCall("isSomeOption")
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
    of "reject": libraryCall("reject")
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
    of "spellingHint": libraryCall("spellingHint")
    of "RecordPosition": dest.bindSym "RecordPosition"
    of "position": libraryCall("position")
    of "checkedSpelling": libraryCall("checkedSpelling")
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

proc convertedOutput(c: var Code; opts: Options; value: string; indent: int; unframed, checkWire: bool): string =
  let output = c.conversion(opts, value, false)
  if unframed: c.guardConversion(output, "ssObj", opts.label)
  if checkWire and opts.input.enabled:
    let wire = c.slot(c.bindings.wireType(opts))
    let msg = c.literal("sersir: paired write conversion must return declared wire type on " & opts.label)
    c.line(indent, "when not (typeof(" & output & ") is " & wire & " and " & wire & " is typeof(" & output &
        ")): {.error: " & msg & ".}")
  "serialize(ssWriter, " & output & ")"

proc validateValue(c: var Code; opts: Options; value: string; indent: int) =
  if not opts.validator.hasMore: return
  let call = c.hook(opts.validator, opts, "validate") & "(" & value & ")"
  c.line(indent, call)

proc writeValue(c: var Code; m: Layout; f: Field; indent: int; paired: bool) =
  let v = c.access(m, f)
  c.validateValue(f.opts, v, indent)
  if f.opts.output.enabled:
    let call = c.convertedOutput(f.opts, v, indent, m.transparent, paired)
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
  c.line(indent, "when typeof(ssWriter) is StaticField:")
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

proc recordAccess(c: var Code; m: Layout; r: RecordId; root = "ssObj"): string =
  if r == RootRecord: return root
  var chain: seq[Field] = @[]
  var cur = r
  while cur != RootRecord:
    chain.add m.records[cur].field
    cur = m.records[cur].field.parent
  var base = default(NifCursor)
  for k in countdown(chain.high, 0):
    let f = chain[k]
    var next = createTree()
    next.withTree DotX, f.decl.name.info:
      if base.hasMore: next.addSubtree base
      else: next.addSymUse(c.locals.getOrQuit(root), f.decl.name.info)
      if f.opts.owner == "": next.addIdent f.name
      else:
        next.addSymUse(f.decl.name.symId, f.decl.name.info)
        next.addIntLit f.opts.depth
        next.addStrLit f.opts.owner
    base = snapshot(next)
  result = c.slot(base)

proc writeRecord(c: var Code; m: Layout; lp: LayoutPlan; paired: bool; tag = "") =
  if lp.namedOnly: c.line(2, "requireNamedWriter(ssWriter)")
  for i in 0 ..< m.gates: c.line(2, "var " & gate(GateId(i+1)) & " = false")
  for choice in m.choices:
    if choice.native:
      let target = c.recordAccess(m, choice.owner)
      if choice.parentGate != Shared:
        c.line(2, "if " & gate(choice.parentGate) & ":")
        c.select(choice, target, 4)
      else:
        c.select(choice, target, 2)
      continue
    template tagField: Field = m.fields[choice.tag]
    c.line(2, "if " & gate(tagField.gate) & ":")
    c.select(choice, c.access(m, tagField), 4)
    if lp.tagPrefix:
      c.line(4, "when typeof(ssWriter) is PositionalSerializer:")
      c.line(6, "atPath(" & c.literal(lp.fields[choice.tag].writeKey) & "):")
      c.writeValue(m, tagField, 8, paired)
  # Static layouts need neither a counting pass nor runtime inclusion flags.
  let first = ord(tag != "")
  let width = first + lp.writeWidth
  if lp.fixedWrite:
    c.line(2, "ssWriter.beginRecord(" & $width & ")")
    if first != 0: c.writeTag(2, tag, c.literal(lp.wire))
    var index = first
    for i, f in m.fields:
      template fp: FieldPlan = lp.fields[i]
      if not fp.writeActive: continue
      let key = c.literal(fp.writeKey)
      c.line(2, "atPath(" & key & "):")
      c.fieldKey(4, $index, key)
      c.writeValue(m, f, 4, paired)
      inc index
    c.line(2, "ssWriter.endRecord()")
    return
  c.line(2, "var ssCount = " & $first)
  for i, f in m.fields:
    template fp: FieldPlan = lp.fields[i]
    if not fp.writeActive: continue
    var includeIf = gate(fp.gate)
    if lp.tagPrefix and fp.role == Discriminator: includeIf.add " and (typeof(ssWriter) is NamedSerializer)"
    if f.opts.predicate.hasMore:
      let pred = c.hook(f.opts.predicate, f.opts, "skipSerializeIf")
      let call = pred & "(" & c.access(m, f) & ")"
      c.line(2, "var ssWrite" & $i & " = " & includeIf)
      c.line(2, "if ssWrite" & $i & ":")
      c.line(4, "atPath(" & c.literal(fp.writeKey) & "):")
      c.line(6, "ssWrite" & $i & " = not " & call)
    elif fp.missing == RestoreNone:
      c.line(2, "var ssWrite" & $i & " = " & includeIf)
      c.line(2, "if ssWrite" & $i & ": ssWrite" & $i & " = isSomeOption(" & c.access(m, f) & ")")
    else:
      c.line(2, "let ssWrite" & $i & " = " & includeIf)
    c.line(2, "if ssWrite" & $i & ": inc ssCount")
  c.line(2, "ssWriter.beginRecord(ssCount)")
  if first != 0: c.writeTag(2, tag, c.literal(lp.wire))
  c.line(2, "var ssIndex = " & $first)
  for i, f in m.fields:
    template fp: FieldPlan = lp.fields[i]
    if not fp.writeActive: continue
    let key = c.literal(fp.writeKey)
    c.line(2, "if ssWrite" & $i & ":")
    c.line(4, "atPath(" & key & "):")
    c.fieldKey(6, "ssIndex", key)
    c.writeValue(m, f, 6, paired)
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

proc emitWriter(c: var Code; schema: Schema; plan: SchemaPlan; path: ForwardPath) =
  let paired = plan.mode == PairedMode
  if plan.strategy == TransparentNode:
    template m: Layout = schema.layouts[RootLayout]
    discard c.cycleGuard(path, m, true)
    c.writeValue(m, m.fields[plan.participant], 2, paired)
    return
  if plan.strategy == RecordNode:
    c.writeRecord(schema.layouts[RootLayout], plan.layouts[RootLayout], paired)
    return
  # Match the resolved enum symbol. A binding pattern re-resolves the label
  # by name and fails if a client imports the type without its constructors.
  # Guard every payload read with the exact branch declaring the field.
  let tagged = schema.opts.tagging.kind in {InternalTag, AdjacentTag}
  if tagged: c.line(2, "requireNamedWriter(ssWriter)")
  c.line(2, "case ssObj")
  for index, m in schema.layouts:
    template lp: LayoutPlan = plan.layouts[index]
    c.line(2, "of " & c.slot(m.ctor) & ":")
    if schema.opts.tagging.kind == InternalTag:
      c.indented(2):
        c.writeRecord(m, lp, paired, c.literal(schema.opts.tag))
      continue
    let name = c.literal(if tagged: schema.opts.content else: lp.wire)
    if tagged:
      c.line(4, "ssWriter.beginRecord(2)")
      c.writeTag(4, c.literal(schema.opts.tag), c.literal(lp.wire))
    c.line(4, "atPath(" & name & "):")
    if tagged: c.fieldKey(6, "1", name)
    else: c.openVariant(index, name)
    c.indented(4):
      c.writeRecord(m, lp, paired)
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

proc emitKeyTable(c: var Code; lp: LayoutPlan): int =
  # Sort spellings, not slots. Keep aliases distinct for precise error paths.
  var entries: seq[Spelling] = @[]
  for i, fp in lp.fields:
    for key in fp.inputs:
      entries.add (name: key, slot: i)
  if entries.len == 0: return 0
  entries.sort(compareNames)
  var literals: seq[string] = @[]
  var names: seq[string] = @[]
  var slots: seq[string] = @[]
  # The hint is independent of the wire index: resume after any matched
  # slot, even if a field was gated out, aliased or omitted by a predicate.
  var order = Pool[FieldId, string]()
  for fp in lp.fields: order.add "-1"
  for i, entry in entries:
    literals.add c.literal(entry.name)
    names.add entry.name
    slots.add $entry.slot
    if entry.name == lp.fields[entry.slot].writeKey and plainIdentifier(entry.name):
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

proc emitKey(c: var Code; lp: LayoutPlan; spellings: int; canSkip: bool) =
  let count = lp.readCount
  let n = if lp.tagPrefix: "ssCount" else: $count
  let names = if spellings != 0: "ssNames" else: "EmptyNames"
  let expected = if spellings != 0: "ssExpected" else: "spellingHint(-1)"
  let lookup = if spellings != 0: "ssLookup" else: "EmptyPlan"
  let skipExpr = if canSkip: "typeof(ssReader) is Skippable" else: "false"
  c.line(4, "var ssSlot = -1")
  c.line(4, "var ssPath = \"\"")
  c.line(4, "when typeof(ssReader) is NamedDeserializer:")
  c.line(6, "when typeof(ssReader) is MatchedFields:")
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
    c.line(10, "ssExpected = spellingHint(ssOrder[ssSlot])")
    c.line(10, "ssPath = ssNames[ssMatch]")
  else:
    c.line(10, "discard checkedSpelling(ssId, 0)")
  c.line(6, "else:")
  c.line(8, "let ssKey = ssReader.nextField(RecordPosition(ssIndex), 0)")
  c.line(8, "case ssKey")
  c.line(8, "of NameEnd(): break")
  c.line(8, "of ByName(ssName):")
  c.line(10, "ssPath = ssName")
  if lp.fields.len != 0:
    c.line(10, "case ssName")
    for i, fp in lp.fields:
      var keyNames: seq[string] = @[]
      for key in fp.inputs: keyNames.add c.literal(key)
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
    if lp.tagPrefix:
      c.line(8, "if ssNumber < 0 or ssCount <= ssNumber: reject(unknownField, \"unknown field index\")")
      c.line(8, "let ssOrdinal = ssPositions[ssNumber]")
      c.line(8, "case ssOrdinal")
    else: c.line(8, "case ssNumber")
    var index = 0
    for i, fp in lp.fields:
      if not fp.readActive: continue
      c.line(8, "of " & $index & ":")
      c.line(10, "ssSlot = " & $i)
      c.line(10, "ssPath = " & c.literal(fp.canonicalKey))
      inc index
    c.line(8, "else: reject(unknownField, \"unknown field index\")")

func value(i: FieldId): string = "ssValue" & $i
func seen(i: FieldId): string = "present(" & value(i) & ")"
func ignored(i: FieldId): string = "ssIgnored" & $i

proc storage(lp: LayoutPlan; i: FieldId): string =
  let loc = lp.fields[i].storage
  if loc.kind != GroupedSlot: return value(i)
  result = "ssGroup" & $loc.group & "[" & $loc.offset & "]"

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

proc readPrefix(c: var Code; m: Layout; lp: LayoutPlan) =
  # Positional adapters need the exact active field count *before* opening
  # the payload. Prefix only the active selectors, in declaration order.
  let count = lp.readCount
  c.line(2, "var ssCount = " & $count)
  c.line(2, "when typeof(ssReader) is PositionalDeserializer:")
  for i in 0 ..< m.gates: c.line(4, "var " & gate(GateId(i+1)) & " = false")
  for choice in m.choices:
    template f: Field = m.fields[choice.tag]
    let key = c.literal(lp.fields[choice.tag].canonicalKey)
    c.line(4, "if " & gate(f.gate) & ":")
    c.line(6, "atPath(" & key & "):")
    c.readValue(f, value(choice.tag), 8)
    c.select(choice, "peekTag(" & value(choice.tag) & ", " & key & ")", 6)
  # Even a closed default(array) can call client default(int) for each element.
  c.line(4, "var ssPositions = [" & repeat("0, ", count) & "]")
  c.line(4, "ssCount = 0")
  var ordinal = 0
  for fp in lp.fields:
    if not fp.readActive: continue
    if fp.role != Discriminator:
      c.line(4, "if " & gate(fp.gate) & ":")
      c.line(6, "ssPositions[ssCount] = " & $ordinal)
      c.line(6, "inc ssCount")
    inc ordinal

proc isUntagged(m: Layout; choice: Choice): bool =
  choice.native or m.fields[choice.tag].opts.untagged

proc untaggedOwners(m: Layout; gate: GateId): seq[tuple[choice: ChoiceId, arm: GateId]] =
  result = @[]
  var cur = gate
  while cur != Shared:
    var next = Shared
    for cIdx, choice in m.choices:
      var matched = false
      for arm in choice.arms:
        if arm.id == cur:
          if m.isUntagged(choice):
            result.add (choice: cIdx, arm: arm.id)
          next = choice.parentGate
          matched = true
          break
      if matched: break
    if next == cur: break
    cur = next

proc inputPath(c: var Code; fp: FieldPlan; i: FieldId): string =
  if fp.pathSource == DynamicSpelling: "ssSpelling" & $i else: c.literal(fp.canonicalKey)

proc emitRead(c: var Code; schema: Schema; m: Layout; lp: LayoutPlan) =
  c.line(4, "atPath(ssPath):")
  let small = lp.dispatch == LinearDispatch
  if not small: c.line(6, "case ssSlot")
  for j, group in lp.groups:
    var indices: seq[string] = @[]
    for index in group: indices.add $index
    if small:
      var conds: seq[string] = @[]
      for index in group: conds.add "ssSlot == " & $index
      c.line(6, (if j == GroupId(0): "if " else: "elif ") & conds.join(" or ") & ":")
    else:
      c.line(6, "of " & indices.join(", ") & ":")
    let index = if group.len == m.fields.len: "ssSlot" else: "ssOffset[ssSlot]"
    let dest = "ssGroup" & $j & "[" & index & "]"
    c.line(8, "if present(" & dest & "): reject(duplicateField, \"duplicate field\")")
    c.readValue(m.fields[group[GroupOffset(0)]], dest, 8)
  var firstLinear = lp.groups.len == 0
  for i, f in m.fields:
    template fp: FieldPlan = lp.fields[i]
    if lp.grouped(i): continue
    let present = if not fp.readActive: ignored(i) else: seen(i)
    if small:
      c.line(6, (if firstLinear: "if " else: "elif ") & "ssSlot == " & $i & ":")
      firstLinear = false
    else: c.line(6, "of " & $i & ":")
    c.line(8, "if " & present & ": reject(duplicateField, \"duplicate field\")")
    if fp.pathSource == DynamicSpelling:
      c.line(8, "ssSpelling" & $i & " = ssPath")
    if not fp.readActive:
      c.line(8, ignored(i) & " = true")
      c.line(8, "ignoreValue(ssReader)")
    else:
      for owner in m.untaggedOwners(fp.gate):
        c.line(8, "selectBranch(ssChosen" & $owner.choice & ", " & $owner.arm & ")")
      c.readValue(f, value(i), 8)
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

proc defaultFallback(c: var Code; f: Field; fp: FieldPlan): string =
  case fp.missing
  of DefaultFactory:
    result = c.hook(f.opts.missing.factory, f.opts, "defaultWith") & "()"
  of ExplicitDefault:
    result = c.slot(c.bindings.defaultExpr(f.opts.missing.expression, f.opts))
  of RestoreNone:
    result = "emptyOption(" & c.slot(f.decl.typ) & ")"
  of ImplicitDefault, Required:
    result = c.slot(c.bindings.implicitDefault(f))

proc fieldValue(c: var Code; f: Field; fp: FieldPlan; i: FieldId; indent: int; staged = "";
    transparent = false): string =
  let v = if staged == "": value(i) else: staged
  if fp.missing != Required or not fp.readActive:
    let typ = c.slot(f.decl.typ)
    let slot = "filled[" & typ & "]("
    let fallback = c.defaultFallback(f, fp)
    let needsPath = not transparent and fp.missing == DefaultFactory
    # Ignored inputs keep just a presence bit. Materialize their default into a
    # slot right at declaration order so effects execute strictly in LR order.
    if not fp.readActive:
      let target = if staged == "": "ssSkipped" & $i else: staged
      if staged == "": c.line(indent, "var " & target & " = emptySlot(" & typ & ")")
      if needsPath:
        c.line(indent, "atPath(" & c.inputPath(fp, i) & "):")
        c.line(indent + 2, target & " = " & slot & fallback & ")")
      else:
        c.line(indent, target & " = " & slot & fallback & ")")
      return "takeReady(" & target & ")"
    if needsPath:
      c.line(indent, "if not present(" & v & "):")
      c.line(indent + 2, "atPath(" & c.inputPath(fp, i) & "):")
      c.line(indent + 4, v & " = " & slot & fallback & ")")
    else:
      c.line(indent, "if not present(" & v & "): " & v & " = " & slot & fallback & ")")
  if staged != "": return "takeReady(" & v & ")"
  result = "takeField(" & v & ", " & c.literal(fp.canonicalKey) & ")"

proc infer(c: var Code; choiceIdx: ChoiceId; choice: Choice): string =
  let chosen = "ssChosen" & $choiceIdx
  var fallback = Shared
  for arm in choice.arms:
    if arm.empty:
      fallback = arm.id
      break
  if fallback != Shared:
    return "fallbackBranch(" & chosen & ", " & $fallback & ")"
  result = chosen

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

proc finish(c: var Code; m: Layout; lp: LayoutPlan; model: string; indent: int; items: Pool[FieldId, string];
            active: seq[GateId]; tags: seq[string]) =
  var fields = tags
  c.arguments(m, items, active, RootRecord, fields)
  c.line(indent, "result = " & model & "(" & fields.join(", ") & ")")
  # Inspect only constructed fields, including absent options and defaults.
  for i, f in m.fields:
    if f.gate notin active or not f.opts.validator.hasMore: continue
    let field = c.access(m, f, "result")
    if lp.transparent: c.validateValue(f.opts, field, indent)
    else:
      c.line(indent, "atPath(" & c.inputPath(lp.fields[i], i) & "):")
      c.validateValue(f.opts, field, indent+2)

proc construct(c: var Code; m: Layout; lp: LayoutPlan; model: string; indent: int; start: ChoiceId;
               active: seq[GateId]; tags: seq[string]; prepared: Pool[FieldId, string]) =
  # Select before constructing. A constant label is required when the
  # constructor also supplies branch members; never switch a live object.
  for i in int(start) ..< m.choices.len:
    template choice: Choice = m.choices[ChoiceId(i)]
    if choice.native:
      let selected = c.infer(ChoiceId(i), choice)
      c.line(indent, "case " & selected)
      for arm in choice.arms:
        c.line(indent, "of " & $arm.id & ":")
        c.construct(m, lp, model & "." & c.slot(head(arm.labels)), indent+2, ChoiceId(i+1), active & @[arm.id], tags,
            prepared)
      c.line(indent, "else: reject(invalidValue, \"missing branch evidence\")")
      return
    template f: Field = m.fields[choice.tag]
    if f.gate notin active: continue
    let selector = if prepared.len != 0: prepared[choice.tag]
                   elif f.opts.untagged: c.infer(ChoiceId(i), choice)
                   else: c.fieldValue(f, lp.fields[choice.tag], choice.tag, indent)
    c.line(indent, "case " & selector)
    for arm in choice.arms:
      for label in arm.labels:
        let selected = c.slot(label)
        let test = if f.opts.untagged: $arm.id else: selected
        c.line(indent, "of " & test & ":")
        let tag = c.name(f) & ": " & selected
        c.construct(m, lp, model, indent+2, ChoiceId(i+1), active & @[arm.id], tags & @[tag], prepared)
    if f.opts.untagged: c.line(indent, "else: reject(invalidValue, \"missing branch evidence\")")
    return
  var items = default(Pool[FieldId, string])
  for f in m.fields: items.add ""
  var reqNames, reqPresent: seq[string] = @[]
  template flushRequired() =
    if reqNames.len > 0:
      c.line(indent, "requireFields([" & reqPresent.join(", ") & "], [" & reqNames.join(", ") & "])")
      reqNames.setLen(0)
      reqPresent.setLen(0)
  if prepared.len == 0:
    # Step 2a: reject ALL supplied inactive fields (including skipped) before any restore.
    for i, f in m.fields:
      template fp: FieldPlan = lp.fields[i]
      if fp.gate notin active and not f.opts.untagged:
        let presentCheck = if fp.readActive: seen(i) else: ignored(i)
        c.line(indent, "if " & presentCheck & ":")
        c.line(indent+2, "atPath(" & c.inputPath(fp, i) & "): reject(invalidValue, \"inactive field\")")
  # Step 2b: validate required fields and materialize defaults strictly in declaration order.
  for i, f in m.fields:
    template fp: FieldPlan = lp.fields[i]
    if prepared.len != 0:
      if fp.gate in active and fp.role != Discriminator: items[i] = prepared[i]
    elif fp.gate in active and fp.role != Discriminator:
      if not fp.readActive or fp.missing != Required:
        flushRequired()
        items[i] = c.fieldValue(f, fp, i, indent)
      else:
        reqNames.add c.literal(fp.canonicalKey)
        reqPresent.add "supplied(" & value(i) & ")"
        items[i] = "takeReady(" & value(i) & ")"
  if prepared.len == 0: flushRequired()
  c.finish(m, lp, model, indent, items, active, tags)

proc requireBatch(c: var Code; keys: seq[string]; checks: string) =
  if keys.len == 0: return
  c.line(2, "const ssRequired = [" & keys.join(", ") & "]")
  c.line(2, "requireFields(" & checks & ", ssRequired)")

proc choicesOf(m: Layout; r: RecordId): seq[ChoiceId] =
  result = @[]
  for cIdx, choice in m.choices:
    if choice.owner == r: result.add cIdx

proc emitRecordBuild(c: var Code; m: Layout; lp: LayoutPlan; r: RecordId; target, typ: string;
                     indent: int; start: int; rChoices: seq[ChoiceId]; active: seq[GateId];
                     tags: seq[string]; items: Pool[FieldId, string]; builtChildren: var seq[RecordId]) =
  # Build each direct child record once in the earliest scope where its gate is active.
  for member in m.records[r].members:
    case member
    of NestedRecord(childId):
      if childId in builtChildren: continue
      let childGate = m.records[childId].field.gate
      if childGate in active:
        builtChildren.add childId
        let childVar = "ssRec" & $childId
        let childType = c.slot(m.records[childId].field.decl.typ)
        let childChoices = m.choicesOf(childId)
        var subBuilt = builtChildren
        if childChoices.len == 0:
          c.emitRecordBuild(m, lp, childId, "let " & childVar, childType, indent, 0,
                            childChoices, active, @[], items, subBuilt)
        else:
          c.line(indent, "var " & childVar & " = emptySlot(" & childType & ")")
          c.emitRecordBuild(m, lp, childId, childVar & " = filled[" & childType & "]", childType,
                            indent, 0, childChoices, active, @[], items, subBuilt)
    of LeafField(_): discard
  var idx = start
  while idx >= 0 and idx < rChoices.len:
    let cIdx = rChoices[idx]
    template choice: Choice = m.choices[cIdx]
    if choice.parentGate notin active:
      inc idx
      continue
    if choice.native:
      c.line(indent, "case ssChosen" & $cIdx)
      for arm in choice.arms:
        c.line(indent, "of " & $arm.id & ":")
        var branchBuilt = builtChildren
        c.emitRecordBuild(m, lp, r, target, typ & "." & c.slot(head(arm.labels)), indent + 2,
                          idx + 1, rChoices, active & @[arm.id], tags, items, branchBuilt)
      c.line(indent, "else: reject(invalidValue, \"missing branch evidence\")")
      return
    template f: Field = m.fields[choice.tag]
    let selExpr =
      if f.opts.untagged: "ssChosen" & $cIdx
      elif choice.parentGate == Shared: "ssTag" & $choice.tag
      else: "peekTag(ssTagSlot" & $choice.tag & ", " & c.literal(lp.fields[choice.tag].canonicalKey) & ")"
    c.line(indent, "case " & selExpr)
    for arm in choice.arms:
      for label in arm.labels:
        let selected = c.slot(label)
        let test = if f.opts.untagged: $arm.id else: selected
        c.line(indent, "of " & test & ":")
        let tagArg = c.name(f) & ": " & selected
        var branchBuilt = builtChildren
        c.emitRecordBuild(m, lp, r, target, typ, indent + 2, idx + 1, rChoices,
                          active & @[arm.id], tags & @[tagArg], items, branchBuilt)
    if f.opts.untagged:
      c.line(indent, "else: reject(invalidValue, \"missing branch evidence\")")
    return
  var args = tags
  for member in m.records[r].members:
    case member
    of NestedRecord(childId):
      template cf: Field = m.records[childId].field
      if cf.gate notin active: continue
      let childVar = "ssRec" & $childId
      let childExpr = if m.choicesOf(childId).len == 0: childVar else: "takeReady(" & childVar & ")"
      args.add c.name(cf) & ": " & childExpr
    of LeafField(i):
      template lf: Field = m.fields[i]
      if lf.gate notin active or lf.role == Discriminator: continue
      if items[i] != "": args.add c.name(lf) & ": " & items[i]
  let ctorExpr = typ & "(" & args.join(", ") & ")"
  if target.startsWith("let "): c.line(indent, target & " = " & ctorExpr)
  elif target.endsWith("]"): c.line(indent, target & "(" & ctorExpr & ")")
  else: c.line(indent, target & " = " & ctorExpr)

proc constructIndependent(c: var Code; m: Layout; lp: LayoutPlan; model: string) =
  # Constructor graph (S12 / S25): resolve selectors and active gates first,
  # reject supplied inactive leaves, run ordered checks/restores/validators once,
  # then construct each record in its earliest known-active scope without
  # Cartesian duplication of independent children.
  var ready, keys: seq[string] = @[]
  var items = default(Pool[FieldId, string])
  for f in m.fields: items.add ""
  for g in 0 ..< m.gates:
    c.line(2, "var " & gate(GateId(g + 1), "ssActive") & " = false")
  for cIdx, choice in m.choices:
    let conditional = choice.parentGate != Shared
    let step = if conditional: 4 else: 2
    if not choice.native and not m.fields[choice.tag].opts.untagged and conditional:
      let i = choice.tag
      c.line(2, "var ssTagSlot" & $i & " = emptySlot(" & c.slot(m.fields[i].decl.typ) & ")")
    if conditional:
      c.line(2, "if " & gate(choice.parentGate, "ssActive") & ":")
    if choice.native or m.fields[choice.tag].opts.untagged:
      let inferred = c.infer(cIdx, choice)
      c.line(step, "ssChosen" & $cIdx & " = " & inferred)
      c.line(step, "case ssChosen" & $cIdx)
      for arm in choice.arms:
        c.line(step, "of " & $arm.id & ": " & gate(arm.id, "ssActive") & " = true")
      c.line(step, "else: reject(invalidValue, \"missing branch evidence\")")
    else:
      let i = choice.tag
      template f: Field = m.fields[i]
      let selector = c.fieldValue(f, lp.fields[i], i, step)
      if conditional:
        let tmp = "ssTagTmp" & $i
        c.line(step, "let " & tmp & " = " & selector)
        c.select(choice, tmp, step, "ssActive")
        c.line(step, "ssTagSlot" & $i & " = filled[" & c.slot(f.decl.typ) & "](" & tmp & ")")
        c.line(2, "elif " & seen(i) & ":")
        c.line(4, "atPath(" & c.inputPath(lp.fields[i], i) & "): reject(invalidValue, \"inactive field\")")
      else:
        let tag = "ssTag" & $i
        c.line(step, "let " & tag & " = " & selector)
        c.select(choice, tag, step, "ssActive")
  for i, f in m.fields:
    template fp: FieldPlan = lp.fields[i]
    if fp.role == Discriminator or fp.gate == Shared: continue
    let active = gate(fp.gate, "ssActive")
    let presentCheck = if fp.readActive: seen(i) else: ignored(i)
    c.line(2, "if not " & active & " and " & presentCheck & ":")
    c.line(4, "atPath(" & c.inputPath(fp, i) & "): reject(invalidValue, \"inactive field\")")
  template flushIndependent() =
    if keys.len > 0:
      c.requireBatch(keys, "[" & ready.join(", ") & "]")
      keys.setLen(0)
      ready.setLen(0)
  for i, f in m.fields:
    template fp: FieldPlan = lp.fields[i]
    if fp.role == Discriminator: continue
    let active = gate(fp.gate, "ssActive")
    let key = c.literal(fp.canonicalKey)
    if not fp.readActive:
      flushIndependent()
      let slotName = "ssSkipped" & $i
      c.line(2, "var " & slotName & " = emptySlot(" & c.slot(f.decl.typ) & ")")
      let conditional = fp.gate != Shared
      if conditional: c.line(2, "if " & active & ":")
      items[i] = c.fieldValue(f, fp, i, (if conditional: 4 else: 2), slotName)
    elif fp.missing != Required:
      flushIndependent()
      let conditional = fp.gate != Shared
      if conditional: c.line(2, "if " & active & ":")
      items[i] = c.fieldValue(f, fp, i, (if conditional: 4 else: 2), value(i))
    else:
      items[i] = "takeReady(" & value(i) & ")"
      let skip = if fp.gate == Shared: "" else: "not " & active & " or "
      ready.add skip & "supplied(" & value(i) & ")"
      keys.add key
  flushIndependent()
  # Validate all participating active fields once in declaration order.
  for i, f in m.fields:
    template fp: FieldPlan = lp.fields[i]
    if not f.opts.validator.hasMore: continue
    let conditional = fp.gate != Shared
    let step = if conditional: 4 else: 2
    if fp.role == Discriminator:
      let tagExpr =
        if conditional: "peekTag(ssTagSlot" & $i & ", " & c.literal(fp.canonicalKey) & ")"
        else: "ssTag" & $i
      if conditional: c.line(2, "if " & gate(fp.gate, "ssActive") & ":")
      c.line(step, "atPath(" & c.inputPath(fp, i) & "):")
      c.validateValue(f.opts, tagExpr, step + 2)
    else:
      let typ = c.slot(f.decl.typ)
      if conditional:
        let vSlot = "ssValidated" & $i
        c.line(2, "var " & vSlot & " = emptySlot(" & typ & ")")
        c.line(2, "if " & gate(fp.gate, "ssActive") & ":")
        c.line(4, "let ssValTmp" & $i & " = " & items[i])
        c.line(4, "atPath(" & c.inputPath(fp, i) & "):")
        c.validateValue(f.opts, "ssValTmp" & $i, 6)
        c.line(4, vSlot & " = filled[" & typ & "](ssValTmp" & $i & ")")
        items[i] = "takeReady(" & vSlot & ")"
      else:
        let vLocal = "ssValidated" & $i
        c.line(2, "let " & vLocal & " = " & items[i])
        c.line(2, "atPath(" & c.inputPath(fp, i) & "):")
        c.validateValue(f.opts, vLocal, 4)
        items[i] = vLocal
  # Bind cheap scalars once for multi-branch owner records.
  var ownerChoices = default(Pool[RecordId, int])
  for r in m.records: ownerChoices.add 0
  for choice in m.choices: inc ownerChoices[choice.owner]
  for i, f in m.fields:
    template fp: FieldPlan = lp.fields[i]
    if fp.role == Discriminator or scalarKey(f.decl.typ) == "": continue
    if ownerChoices[fp.parent] < 2: continue
    let local = "ssScalar" & $i
    var expr = items[i]
    if fp.gate != Shared:
      let zero = if f.decl.typ.typeKind == BoolT: "false" else: c.slot(f.decl.typ) & "(0)"
      expr = "(if " & gate(fp.gate, "ssActive") & ": " & expr & " else: " & zero & ")"
    c.line(2, "let " & local & " = " & expr)
    items[i] = local
  var built: seq[RecordId] = @[]
  c.emitRecordBuild(m, lp, RootRecord, "result", model, 2, 0, m.choicesOf(RootRecord), @[Shared], @[], items, built)

proc constructBatch(c: var Code; m: Layout; lp: LayoutPlan; model: string) =
  # Preserve exact declaration order for required checks and default factories:
  # flush contiguous required runs before any subsequent default or skipped field
  # so a missing earlier key stops before invoking later factories.
  let uniform = lp.groups.len == 1 and lp.groups[GroupId(0)].len == m.fields.len
  var allRequired = true
  for fp in lp.fields:
    if not fp.readActive or fp.missing != Required:
      allRequired = false
      break
  var fields = default(Pool[FieldId, string])
  if allRequired:
    var names, present: seq[string] = @[]
    for i, fp in lp.fields:
      let v = lp.storage(i)
      names.add c.literal(fp.canonicalKey)
      if not uniform: present.add "supplied(" & v & ")"
      fields.add "takeReady(" & v & ")"
    let checks = if uniform: "ssGroup0" else: "[" & present.join(", ") & "]"
    c.requireBatch(names, checks)
    c.finish(m, lp, model, 2, fields, @[Shared], @[])
    return
  var runNames, runPresent: seq[string] = @[]
  template flushRun() =
    if runNames.len > 0:
      c.requireBatch(runNames, "[" & runPresent.join(", ") & "]")
      runNames.setLen(0)
      runPresent.setLen(0)
  for i, f in m.fields:
    template fp: FieldPlan = lp.fields[i]
    if not fp.readActive:
      flushRun()
      fields.add c.fieldValue(f, fp, i, 2)
    elif fp.missing != Required:
      flushRun()
      let v = lp.storage(i)
      fields.add c.fieldValue(f, fp, i, 2, v)
    else:
      let v = lp.storage(i)
      runNames.add c.literal(fp.canonicalKey)
      runPresent.add "supplied(" & v & ")"
      fields.add "takeReady(" & v & ")"
  flushRun()
  c.finish(m, lp, model, 2, fields, @[Shared], @[])

proc readRecord(c: var Code; schema: Schema; m: Layout; lp: LayoutPlan; model: string) =
  if lp.namedOnly: c.line(2, "requireNamedReader(ssReader)")
  for j, group in lp.groups:
    let typ = c.slot(m.fields[group[GroupOffset(0)]].decl.typ)
    # Do not let default(array) call client default(object) on a slot.
    let empty = "emptySlot(" & typ & "), "
    c.line(2, "var ssGroup" & $j & " = [" & repeat(empty, group.len) & "]")
  if lp.groups.len > 0 and lp.groups[GroupId(0)].len != m.fields.len:
    c.line(2, "const ssOffset = [" & lp.offsets() & "]")
  for i, f in m.fields:
    template fp: FieldPlan = lp.fields[i]
    if fp.pathSource == DynamicSpelling:
      c.line(2, "var ssSpelling" & $i & " = " & c.literal(fp.canonicalKey))
    if not fp.readActive:
      c.line(2, "var " & ignored(i) & " = false")
    elif not lp.grouped(i):
      c.line(2, "var " & value(i) & " = emptySlot(" & c.slot(f.decl.typ) & ")")
  for cIdx, choice in m.choices:
    if m.isUntagged(choice):
      c.line(2, "var ssChosen" & $cIdx & " = -1")
  if lp.tagPrefix: c.readPrefix(m, lp)
  let internal = schema.opts.tagging.kind == InternalTag
  if internal:
    c.line(2, "var ssIndex = 1")
  else:
    c.line(2, "ssReader.openRecord()")
    c.line(2, "var ssIndex = 0")
  let spellings = c.emitKeyTable(lp)
  c.line(2, "while true:")
  c.emitKey(lp, spellings, not internal and schema.opts.extras.kind == IgnoreExtras)
  c.emitRead(schema, m, lp)
  c.line(2, "ssReader.closeRecord()")
  if not lp.namedOnly:
    let expectedCount = if lp.tagPrefix: "ssCount" else: $lp.readCount
    c.line(2, "when typeof(ssReader) is PositionalDeserializer:")
    c.line(4, "requireWidth(ssIndex, " & expectedCount & ")")
  var hasChildChoice = false
  for choice in m.choices:
    if choice.owner != RootRecord:
      hasChildChoice = true
      break
  if hasChildChoice:
    c.constructIndependent(m, lp, model)
  else:
    case lp.construct
    of BatchConstruct: c.constructBatch(m, lp, model)
    of SharedChoiceConstruct: c.constructIndependent(m, lp, model)
    of DirectConstruct: c.construct(m, lp, model, 2, ChoiceId(0), @[Shared], @[], default(Pool[FieldId, string]))

proc emitReader(c: var Code; schema: Schema; plan: SchemaPlan; path: ForwardPath) =
  let model = c.slot(schema.model)
  if plan.strategy == TransparentNode:
    template m: Layout = schema.layouts[RootLayout]
    template lp: LayoutPlan = plan.layouts[RootLayout]
    let guard = c.cycleGuard(path, m, false)
    c.readValue(m.fields[plan.participant], "", 2, guard)
    var items = default(Pool[FieldId, string])
    for i, f in m.fields:
      if i == plan.participant: items.add "ssInner"
      else: items.add c.fieldValue(f, lp.fields[i], i, 2, transparent = true)
    c.finish(m, lp, model, 2, items, @[Shared], @[])
    return
  if plan.strategy == RecordNode:
    c.readRecord(schema, schema.layouts[RootLayout], plan.layouts[RootLayout], model)
    return
  var names = default(Pool[LayoutId, string])
  for lp in plan.layouts: names.add c.literal(lp.wire)
  let tagged = schema.opts.tagging.kind in {InternalTag, AdjacentTag}
  let adjacent = schema.opts.tagging.kind == AdjacentTag
  let tag = c.literal(schema.opts.tag)
  let content = c.literal(schema.opts.content)
  if tagged:
    c.line(2, "requireNamedReader(ssReader)")
    c.line(2, "case readTag(ssReader, " & tag & ", [" & names.join(", ") & "])")
  else: c.line(2, "case readVariant(ssReader, [" & names.join(", ") & "])")
  for index, m in schema.layouts:
    template lp: LayoutPlan = plan.layouts[index]
    c.line(2, "of " & $index & ":")
    if adjacent: c.line(4, "readContent(ssReader, " & tag & ", " & content & ")")
    if adjacent or not tagged: c.line(4, "atPath(" & (if adjacent: content else: names[index]) & "):")
    let offset = if tagged and not adjacent: 2 else: 4
    c.indented(offset):
      let ctor = model & "." & c.slot(m.ctor)
      c.readRecord(schema, m, lp, ctor)
    if adjacent: c.line(4, "finishContent(ssReader, " & tag & ", " & content & ")")
    elif not tagged: c.line(4, "finishVariant(ssReader, " & names[index] & ")")
  c.line(2, "else: reject(invalidValue, \"unknown variant\")")

proc generate*(dest: var NifBuilder; m: Schema; plan: SchemaPlan; writing: bool; client: string; path: ForwardPath;
    adapter, value: SymId) =
  # Both entry points instantiate exactly one direction for a concrete model.
  var code = Code(inBody: true, base: -2, bindings: Bindings(client: client), locals: initTable[string, SymId]())
  code.locals[if writing: "ssWriter" else: "ssReader"] = adapter
  code.locals[if writing: "ssObj" else: "result"] = value
  if writing:
    code.line(2, "checkWriteMode(typeof(ssWriter))")
    for opts in m.validators: code.validateValue(opts, "ssObj", 2)
    if plan.strategy == ConvertedNode:
      code.line(2, code.convertedOutput(m.opts, "ssObj", 2, true, plan.mode == PairedMode))
    else: code.emitWriter(m, plan, path)
  else:
    code.line(2, "checkReadMode(typeof(ssReader))")
    if plan.strategy == ConvertedNode:
      code.line(2, "result = " & code.convertedInput(m.opts, true))
    else: code.emitReader(m, plan, path)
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
  let modePrefix =
    if writing and reading: "paired:"
    elif writing: "write:"
    else: "read:"
  # Reserve the empty site for the automatic (pragma-checked) entry point.
  let site = c.literal(modePrefix & (if local: source.sourceModule else: "<external>"))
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
