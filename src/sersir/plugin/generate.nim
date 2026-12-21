## Only the code skeleton goes through `parseStmt`. User identifiers, wire
## names, types and expressions are spliced as nodes, never as source text.
import plugins, nimparser
import std/[strutils, parseutils, algorithm]
from std/opt import Opt
import schema
import markers
import sersir/[layout, protocol]

type Code = object
  base: int
  text: string
  imports: seq[string]
  checks: seq[NifCursor]
  slots: seq[tuple[node: NifCursor, depth: int]]

proc slot(c: var Code; n: NifCursor; depth = 0): string =
  result = "ssNif" & $c.slots.len
  c.slots.add (node: n, depth: depth)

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
    dest.addSubtree c.slots[i].node
  elif n.kind == Ident:
    # Bind only the skeleton. Preserve open lookup for adapter operations and
    # value codecs; never walk substituted user expressions as generated code.
    case n.identText
    of "ssWriteBody": dest.bindSym "ssWriteBody"
    of "ssReadBody": dest.bindSym "ssReadBody"
    of "emptySlot": dest.bindSym "emptySlot"
    of "filled": dest.bindSym "filled"
    of "present": dest.bindSym "present"
    of "takeField": dest.bindSym "takeField"
    of "requireNamed": dest.bindSym "requireNamed"
    of "ignoreValue": dest.bindSym "ignoreValue"
    of "openVariant": dest.bindSym "openVariant"
    of "closeVariant": dest.bindSym "closeVariant"
    of "readVariant": dest.bindSym "readVariant"
    of "finishVariant": dest.bindSym "finishVariant"
    of "atPath": dest.bindSym "atPath"
    of "reject": dest.bindSym "reject"
    of "SerdeFailure": dest.bindSym "SerdeFailure"
    of "Serializer": dest.bindSym "Serializer"
    of "Deserializer": dest.bindSym "Deserializer"
    of "missingField": dest.bindSym "missingField"
    of "duplicateField": dest.bindSym "duplicateField"
    of "unknownField": dest.bindSym "unknownField"
    of "invalidValue": dest.bindSym "invalidValue"
    else: dest.addSubtree n
  elif n.kind == TagLit:
    dest.openTree(n.tagId, n.info)
    for child in n.children: dest.splice(child, c)
    # A resolved constructor key is (kv symbol value [baseDepth]). Nimony
    # computes the depth itself only for keys that are still identifiers.
    if n.tagText == "kv" and n.firstChild.kind == Ident and n.firstChild.identText.startsWith("ssNif"):
      var i = 0
      discard parseInt(n.firstChild.identText, i, 5)
      if c.slots[i].depth > 0: dest.addIntLit c.slots[i].depth
    dest.closeTree()
  else: dest.addSubtree n

proc name(c: var Code; field: Field): string =
  var tree = createTree()
  if field.opts.owner != "": tree.addSymUse(field.decl.name.symId, field.decl.name.info)
  else: tree.addIdent field.name
  result = c.slot(snapshot(tree), if field.opts.owner != "": field.opts.depth else: 0)

proc localModule(c: var Code; n: NifCursor; module, file: string) =
  # Only bring the qualifier into the generated procedure, not the exports.
  if module notin c.imports:
    c.imports.add module
    var node = createTree()
    node.withTree WhenS, n.info:
      node.withTree ElifU, n.info:
        node.withTree CallS, n.info:
          node.addIdent "not"
          node.withTree CallS, n.info:
            node.addIdent "declared"
            node.addIdent module
        node.withTree StmtsS, n.info:
          node.withTree FromimportS, n.info:
            node.addStrLit file
            node.withTree NilX, n.info: discard
    c.checks.add snapshot(node)

proc ownerModule(c: var Code; n: NifCursor): string =
  # A model may only be a transitive dependency. Import relative to the
  # pragma's file, not to the client or the plugin. Verify the owner below.
  let path = n.info.filePath
  let file = path[path.rfind('/') + 1 .. ^1]
  result = if file.endsWith(".nim"): file[0 .. ^5] else: file
  c.localModule(n, result, file)

proc isName(n: NifCursor): bool = n.kind == Ident or n.exprKind == QuotedX

proc isProvider(n: NifCursor): bool =
  n.isName and not (n.kind == Ident and n.identText in ["true", "false", "nil"])

proc qualified(module: string; n: NifCursor): NifCursor =
  var q = createTree()
  q.withTree DotX, n.info:
    q.addIdent module
    q.addSubtree n
  result = snapshot(q)

proc checkedName(c: var Code; module: string; n: NifCursor; opts: Options; role: string): NifCursor =
  result = qualified(module, n)
  let name = if n.kind == Ident: n.identText else: renderNode(n.firstChild)
  var check = createTree()
  check.withTree CallS, n.info:
    check.bindSym "ssCheckHook"
    check.addStrLit opts.source
    check.addStrLit role & "(" & name & ") on " & opts.label
    check.addSubtree result
  c.checks.add snapshot(check)

proc hook(c: var Code; n: NifCursor; opts: Options; role: string): string =
  if n.isName:
    let module = c.ownerModule(n)
    return c.slot(c.checkedName(module, n, opts, role))
  if n.exprKind == DotX: return c.slot(n)
  var err = errorTree("sersir: expected a named " & role & " hook on " & opts.label, n.info)
  result = c.slot(snapshot(err))

# A default expression is not a handler. Let sem decide which names the
# owner declares and which come from system or std/opt before checking
# the complete call. In particular, magic routines are not proc values.
proc mapDefault(dest: var NifBuilder; c: var Code; n: NifCursor; module: string;
                opts: Options; flags: var NifCursor; probe: bool) =
  # Walk the same name positions twice: emit declared() queries, then
  # consume their semantic answers in order. Never probe a field label.
  if n.isProvider:
    if probe:
      for scope in [module, "system", "opt"]:
        dest.withTree CallS, n.info:
          dest.addIdent "declared"
          dest.addSubtree qualified(scope, n)
    else:
      let local = flags.exprKind == TrueX
      skip flags
      let builtin = flags.exprKind == TrueX
      skip flags
      let optional = flags.exprKind == TrueX
      skip flags
      if local or not (builtin or optional):
        dest.addSubtree c.checkedName(module, n, opts, "defaultValue")
      elif builtin: dest.addSubtree qualified("system", n)
      else:
        var marker = createTree()
        marker.bindSym "Opt"
        let origin = moduleId(snapshot(marker).symText)
        dest.addSubtree c.checkedName("opt", n, Options(source: origin, label: opts.label), "defaultValue")
  elif n.kind == TagLit and not (n.exprKind == DotX and n.firstChild.isName):
    if not probe: dest.openTree(n.tagId, n.info)
    var first = true
    for child in n.children:
      if (first and n.tagText in ["infix", "prefix", "kv"]) or (not first and n.exprKind == DotX):
        if not probe: dest.addSubtree child
      else: dest.mapDefault(c, child, module, opts, flags, probe)
      first = false
    if not probe: dest.closeTree()
  elif not probe: dest.addSubtree n

proc defaultExpr(c: var Code; n: NifCursor; opts: Options): string =
  if n.isProvider:
    return c.hook(n, opts, "defaultValue")
  if n.kind != TagLit: return c.slot(n)
  let module = c.ownerModule(n)
  c.localModule(n, "opt", "std/opt")
  var call = createTree()
  call.withTree CallS, n.info:
    call.bindSym "ssDefaultExpr"
    call.addStrLit module
    call.addStrLit opts.source
    call.addStrLit opts.label
    call.addSubtree n
    var flags = default(NifCursor)
    call.mapDefault(c, n, module, opts, flags, true)
  result = c.slot(snapshot(call))

proc resolveDefault*(input: NifCursor): NifBuilder =
  var args = callArgs(input)
  let module = args.stringValue
  skip args
  let source = args.stringValue
  skip args
  let label = args.stringValue
  skip args
  let value = args
  skip args
  var c = default(Code)
  var expr = createTree()
  expr.mapDefault(c, value, module, Options(source: source, label: label), args, false)
  result = createTree()
  result.withTree ExprX, value.info:
    result.withTree StmtsS, value.info:
      for check in c.checks: result.addSubtree check
    result.addSubtree snapshot(expr)

func gate(id: int): string =
  if id == 0: "true" else: "ssGate" & $id

proc access(c: var Code; f: Field): string =
  if f.opts.owner == "" and not (f.payload and f.decl.exported.kind != DotToken):
    return "ssObj." & c.name(f)
  # As in Nimony's reflection, keep the access tied to the declaring module.
  # Only an owner who opted into derivation can authorize private access.
  var tree = createTree()
  tree.withTree DotX, f.decl.name.info:
    tree.addIdent "ssObj"
    tree.addSymUse(f.decl.name.symId, f.decl.name.info)
    tree.addIntLit f.opts.depth
    if f.opts.owner != "": tree.addStrLit f.opts.owner
  result = c.slot(snapshot(tree))

func tagPrefix(m: Layout): bool = m.choices.len != 0 and not m.namedOnly

proc select(c: var Code; choice: Choice; selector: string; indent: int) =
  c.line(indent, "case " & selector)
  for arm in choice.arms:
    var labels: seq[string] = @[]
    for label in arm.labels: labels.add c.slot(label)
    c.line(indent, "of " & labels.join(", ") & ": " & gate(arm.id) & " = true")

proc checkedAt(c: var Code; n: NifCursor; test, message, label: string; indent: int) =
  # Probe only the selected overload at instantiation. Keep the actual call
  # for the compiler's detailed mismatch report. No runtime branch or copy.
  let msg = c.literal("sersir: " & message & " on " & label)
  let stmt = parseStmt("when not compiles(" & test & "): {.error: " & msg & ".}", n.info)
  var t = createTree()
  t.splice(stmt, c)
  c.line(indent, c.slot(snapshot(t)))

proc checked(c: var Code; f: Field; test, message: string; indent: int) =
  c.checkedAt(f.decl.name, test, message, f.opts.label, indent)

proc writeValue(c: var Code; f: Field; indent: int) =
  let v = c.access(f)
  if f.opts.codec.hasMore:
    let call = "serialize(" & c.hook(f.opts.codec, f.opts, "deserWith") & ", " & v & ", ssWriter)"
    c.checked(f, call, "invalid deserWith writer", indent)
    c.line(indent, call)
  elif f.opts.writer.hasMore:
    let call = c.hook(f.opts.writer, f.opts, "serializeWith") & "(" & v & ", ssWriter)"
    c.checked(f, call, "invalid serializeWith", indent)
    c.line(indent, call)
  else:
    let call = "serialize(ssWriter, " & v & ")"
    c.checked(f, call, "missing serialize codec", indent)
    c.line(indent, call)

proc writeRecord(c: var Code; m: Layout) =
  if m.namedOnly: c.line(2, "requireNamed(ssWriter)")
  for i in 1 .. m.gates: c.line(2, "var " & gate(i) & " = false")
  for choice in m.choices:
    let tag = m.fields[choice.tag]
    c.line(2, "if " & gate(tag.gate) & ":")
    c.select(choice, c.access(tag), 4)
    if m.tagPrefix:
      c.line(4, "when not compiles(ssWriter.namedFields()):")
      c.line(6, "atPath(" & c.literal(tag.output) & "):")
      c.writeValue(tag, 8)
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
      c.writeValue(f, 4)
      inc index
    c.line(2, "ssWriter.endRecord()")
    return
  c.line(2, "var ssCount = 0")
  for i, f in m.fields:
    if f.opts.noWrite: continue
    var includeIf = gate(f.gate)
    if m.tagPrefix and f.discriminator: includeIf.add " and compiles(ssWriter.namedFields())"
    if f.opts.predicate.hasMore:
      let pred = c.hook(f.opts.predicate, f.opts, "skipSerializeIf")
      let call = pred & "(" & c.access(f) & ")"
      c.checked(f, "true and " & call, "invalid skipSerializeIf", 2)
      includeIf.add " and not " & call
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
    c.writeValue(f, 6)
    c.line(4, "inc ssIndex")
  c.line(2, "ssWriter.endRecord()")

proc emitWriter(c: var Code; schema: Schema) =
  if not schema.layouts[0].ctor.hasMore:
    c.writeRecord(schema.layouts[0])
    return
  # Match the resolved enum symbol. A binding pattern re-resolves the label
  # by name and fails if a client imports the type without its constructors.
  # Guard every payload read with the exact branch declaring the field.
  c.line(2, "case ssObj")
  for index, m in schema.layouts:
    c.line(2, "of " & c.slot(m.ctor) & ":")
    let name = c.literal(m.wire)
    c.line(4, "atPath(" & name & "):")
    c.line(6, "openVariant(ssWriter, " & name & ", " & $index & ")")
    c.base += 4
    c.writeRecord(m)
    c.base -= 4
    c.line(6, "closeVariant(ssWriter)")

type Spelling = tuple[name: string, slot: int]
func compareNames(a, b: Spelling): int = cmp(a.name, b.name)

proc emitKeyTable(c: var Code; m: Layout): bool =
  # Sort spellings, not slots. Keep aliases distinct for precise error paths.
  var entries: seq[Spelling] = @[]
  for i, f in m.fields:
    for key in f.inputs:
      entries.add (name: key, slot: i)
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
      c.line(6, "of " & names.join(", ") & ": ssSlot = " & $i)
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
func ignored(i: int): string = "ssIgnored" & $i

proc readValue(c: var Code; f: Field; i, indent: int) =
  let slot = "filled[" & c.slot(f.decl.typ) & "]("
  let store = value(i) & " = "
  if f.opts.codec.hasMore:
    let expr = slot & "deserialize(" & c.hook(f.opts.codec, f.opts, "deserWith") & ", ssReader))"
    c.checked(f, expr, "invalid deserWith reader", indent)
    c.line(indent, store & expr)
  elif f.opts.reader.hasMore:
    let hook = c.hook(f.opts.reader, f.opts, "deserializeWith")
    let generic = slot & hook & "[" & c.slot(f.decl.typ) & ", typeof(ssReader)](ssReader))"
    let plain = slot & hook & "(ssReader))"
    c.line(indent, "when compiles(" & generic & "): " & store & generic)
    c.line(indent, "else:")
    c.checked(f, plain, "invalid deserializeWith", indent+2)
    c.line(indent+2, store & plain)
  else:
    let call = "deserialize(ssReader, " & c.slot(f.decl.typ) & ")"
    let typ = f.decl.typ
    if typ.kind == Symbol and typ.symId.symBasename == "openArray":
      c.checked(f, call, "cannot deserialize openArray; use string or TextSpan for text, seq[byte] or ByteSpan for bytes", indent)
    else:
      c.checked(f, call, "missing deserialize codec", indent)
    c.line(indent, store & slot & call & ")")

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
  # Four dense cases already trigger padded computed jumps on native x64.
  # Direct comparisons are cheaper on the small record fixtures; keep
  # switch dispatch for wide schemas.
  let small = m.fields.len <= 4
  if not small: c.line(6, "case ssSlot")
  for i, f in m.fields:
    let present = if f.opts.noRead: ignored(i) else: seen(i)
    if small: c.line(6, (if i == 0: "if " else: "elif ") & "ssSlot == " & $i & ":")
    else: c.line(6, "of " & $i & ":")
    c.line(8, "if " & present & ": reject(duplicateField, \"duplicate field\")")
    if f.opts.noRead:
      c.line(8, ignored(i) & " = true")
      c.line(8, "ignoreValue(ssReader)")
    else: c.readValue(f, i, 8)
  let indent = if m.fields.len == 0: 6 else: 8
  if m.fields.len != 0: c.line(6, "else:")
  if schema.opts.unknown.hasMore:
    let callback = c.hook(schema.opts.unknown, schema.opts, "onUnknownKeys") & "(" & c.literal(schema.name) & ", ssPath)"
    c.checkedAt(schema.opts.unknown, callback, "invalid onUnknownKeys", schema.name, indent)
    c.line(indent, callback)
  if schema.opts.strict: c.line(indent, "reject(unknownField, \"unknown field\")")
  else: c.line(indent, "ignoreValue(ssReader)")
  c.line(4, "inc ssIndex")

proc fieldValue(c: var Code; f: Field; i, indent: int): string =
  if f.opts.hasDefault or f.opts.noRead:
    let typ = c.slot(f.decl.typ)
    let slot = "filled[" & typ & "]("
    var fallback = "default(" & typ & ")"
    if not f.opts.fallback.hasMore:
      c.checked(f, fallback, "no default(T); provide defaultValue", indent)
    else:
      let provider = c.defaultExpr(f.opts.fallback, f.opts)
      if f.opts.fallback.isProvider:
        let generic = provider & "[" & typ & "]()"
        fallback = "(when compiles(" & generic & "): " & generic & " else: " & provider & ")"
      else: fallback = provider
      c.checked(f, slot & fallback & ")", "invalid defaultValue", indent)
    # Ignored inputs keep just a presence bit. Construct their own default
    # only for the selected branch, never from the discarded wire value.
    if f.opts.noRead: return fallback
    c.line(indent, "if not " & seen(i) & ": " & value(i) & " = " & slot & fallback & ")")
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
        let tag = c.name(f) & ": " & selected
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
      fields.add c.name(f) & ": " & item
  c.line(indent, "result = " & model & "(" & fields.join(", ") & ")")

proc readRecord(c: var Code; schema: Schema; m: Layout; model: string) =
  if m.namedOnly: c.line(2, "requireNamed(ssReader)")
  var count = 0
  for i, f in m.fields:
    if f.opts.noRead:
      c.line(2, "var " & ignored(i) & " = false")
    else:
      c.line(2, "var " & value(i) & " = emptySlot(" & c.slot(f.decl.typ) & ")")
      inc count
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
  let model = c.slot(schema.model)
  if not schema.layouts[0].ctor.hasMore:
    c.readRecord(schema, schema.layouts[0], model)
    return
  var names: seq[string] = @[]
  for m in schema.layouts: names.add c.literal(m.wire)
  c.line(2, "case readVariant(ssReader, [" & names.join(", ") & "])")
  for index, m in schema.layouts:
    c.line(2, "of " & $index & ":")
    c.line(4, "atPath(" & names[index] & "):")
    c.base += 4
    let ctor = model & "." & c.slot(m.ctor)
    c.readRecord(schema, m, ctor)
    c.base -= 4
    c.line(4, "finishVariant(ssReader, " & names[index] & ")")
  c.line(2, "else: reject(invalidValue, \"unknown variant\")")

proc generate*(dest: var NifBuilder; m: Schema; writing: bool) =
  # Both entry points instantiate exactly one direction for a concrete model.
  var code = Code(base: -2)
  if writing: code.emitWriter(m)
  else: code.emitReader(m)
  dest.withTree StmtsS, m.model.info:
    for check in code.checks: dest.addSubtree check
    dest.splice(parseStmt(code.text, m.location), code)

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
  let body = " {.untyped, raises: SerdeFailure.} ="
  if writing:
    c.guard(model, target, source, refs, "serialize")
    c.base = 2
    c.line(0, "proc serialize*[ssAdapter: Serializer" & params &
        "](ssWriter: var ssAdapter; ssObj: " & typ & ")" & body)
    c.line(2, "ssWriteBody(" & typ & ", " & site & ")")
    c.base = 0
  if reading:
    c.guard(model, target, source, refs, "deserialize")
    c.base = 2
    c.line(0, "proc deserialize*[ssAdapter: Deserializer" & params &
        "](ssReader: var ssAdapter; ssType: typedesc[" & typ & "]): " & typ & body)
    c.line(2, "ssReadBody(" & typ & ", " & site & ")")
    c.base = 0
  let code = parseStmt(c.text, model.info)
  if code.stmtKind == StmtsS:
    for item in code.children: dest.splice(item, c)
  else: dest.splice(code, c)
