## Typed plugin: register explicit overloads, decide marker constraints, or
## instantiate one codec body. All requests use Nimony's declaration cache.
import plugins, schema, generate, markers

proc markerModule(): string =
  # Match our pragmas by symbol owner, not by spelling at the use site.
  var marker = createTree()
  marker.bindSym "serde"
  result = moduleId(snapshot(marker).symText)

proc markedRegistration(source: TypeDecl; refs: int; origin, direction: string): bool =
  # The marker belongs to the nominal type, not every reference to its
  # fields. Only `ref object` has a reference in the declaration itself.
  refs == ord(source.innerObject) and source.marked(origin, direction)

proc registerModels(input, defs: NifCursor; op: string): NifBuilder {.raises: SchemaError.} =
  var models: seq[tuple[typ, name: NifCursor]] = @[]
  var missing: seq[SymId] = @[]
  var arg = callArgs(input)
  while arg.hasMore:
    # A specialized ref object arrives as (ref Instance (notnil)), not
    # as a symbol. Keep the original argument for the emitted signature.
    let name = if arg.typeKind == RefT: arg.firstChild else: arg
    if name.kind != Symbol: bad(arg, "expected a named object type")
    for m in models:
      if m.typ.kind == arg.kind and m.name.symId == name.symId: bad(arg, "duplicate model " & spelling(name))
    models.add (typ: arg, name: name)
    if not findDecl(defs, name.symId).hasMore and name.symId notin missing: missing.add name.symId
    skip arg
  if models.len == 0: bad(input, "expected at least one model")
  if missing.len != 0: return needTypes(missing)
  result = createTree()
  result.withTree StmtsS, input.info:
    for entry in models:
      let model = entry.name
      let node = findTypeDecl(defs, model.symId)
      if not node.hasMore: bad(model, "expected an object type")
      # Aliases share a registration, but ref changes the overload type.
      # Follow it to find the fields without discarding it from the key.
      let decl = node.asTypeDecl
      var target = decl
      var refs = if entry.typ.typeKind == RefT: 1 else: 0
      var seen: seq[SymId] = @[]
      while target.body.kind == Symbol or target.body.typeKind == RefT:
        var name = target.body
        if name.typeKind == RefT:
          inc refs
          name = name.firstChild
          if name.typeKind == AtT: name = name.firstChild
        if name.kind != Symbol: break
        if name.symId in seen: bad(model, "cyclic model: " & spelling(model))
        seen.add name.symId
        let next = findTypeDecl(defs, name.symId)
        if not next.hasMore: return needTypes(name.symId)
        target = next.asTypeDecl
      if target.body.typeKind != ObjectT:
        bad(model, "expected an object or ref object: " & spelling(model))
      var source = target
      if target.genericHead.hasMore:
        let head = target.genericHead.symId
        let definition = findTypeDecl(defs, head)
        if not definition.hasMore: return needTypes(head)
        source = definition.asTypeDecl
      # A generic alias could fix or constrain some arguments. Binding the
      # whole target family would register unrelated specializations.
      if refs > 0 and decl.isGeneric and (source.name.symId.symBasename != model.symId.symBasename & ".Obj" or
          source.sourceModule != decl.sourceModule):
        bad(model, "generic ref alias " & spelling(model) & "; register a concrete specialization")
      let writing = op != "deriveDeserialize"
      let reading = op != "deriveSerialize"
      let origin = markerModule()
      if writing and source.markedRegistration(refs, origin, "serialize"):
        bad(model, "duplicate serialize registration for " & spelling(model))
      if reading and source.markedRegistration(refs, origin, "deserialize"):
        bad(model, "duplicate deserialize registration for " & spelling(model))
      result.register(entry.typ, input.info, decl, target, source, refs, writing, reading)

proc requestSelectors(node, defs: NifCursor; missing: var seq[SymId]) =
  # An else arm needs the enum members not mentioned in the explicit arms.
  if node.stmtKind == CaseS:
    let tag = node.firstChild.asLocal.typ
    if tag.kind == Symbol:
      for arm in node.children:
        if arm.otherKind == ElseU and not findDecl(defs, tag.symId).hasMore and tag.symId notin missing:
          missing.add tag.symId
  if node.typeKind == ObjectT or node.stmtKind in {CaseS, StmtsS} or node.otherKind in {OfU, ElseU}:
    for child in node.children: requestSelectors(child, defs, missing)

proc checkHook(input: NifCursor): NifBuilder {.raises: SchemaError.} =
  # Nimony preserves raw arguments of custom pragmas, even for typed formals.
  # Check the resolved owner as well as qualifying the call: two modules may
  # have the same basename. Never accept a client replacement by accident.
  var arg = callArgs(input)
  let owner = arg.stringValue
  skip arg
  let label = arg.stringValue
  skip arg
  template check(sym: NifCursor) =
    if sym.kind != Symbol or moduleId(sym.symText) != owner:
      bad(arg, "cannot resolve " & label & "; export the handler from the model module")
  if arg.kind == TagLit and arg.tagText in ["ochoice", "cchoice"]:
    for sym in arg.children: check(sym)
  else: check(arg)
  result = createTree()
  result.withTree StmtsS, input.info: discard

proc expand(input, defs: NifCursor): NifBuilder {.raises: SchemaError.} =
  let op = pluginName(input)
  if op == "ssCheckHook": return checkHook(input)
  if op == "ssDefaultExpr": return resolveDefault(input)
  if op in ["deriveSerde", "deriveSerialize", "deriveDeserialize"]:
    return registerModels(input, defs, op)
  let model = callArgs(input)
  var anchor = model
  skip anchor
  let origin = markerModule()
  let writing = op in ["writeFlag", "ssWriteBody"]
  let direction = if writing: "serialize" else: "deserialize"
  var hierarchy: seq[TypeDecl] = @[]
  var seen, missing: seq[SymId] = @[]
  var arg = model
  var refs = 0
  while arg.kind != DotToken:
    if arg.typeKind == RefT:
      inc refs
      arg = arg.firstChild
    if arg.kind != Symbol: bad(arg, "expected a nominal type")
    if arg.symId in seen: bad(arg, "cyclic base type")
    seen.add arg.symId
    let n = findDecl(defs, arg.symId)
    if not n.hasMore:
      missing.add arg.symId
      break
    if isTypevarDecl(n): return deferExpansion()
    let decl = n.asTypeDecl
    if decl.body.typeKind == RefT or decl.body.kind == Symbol:
      arg = decl.body
      continue
    if hierarchy.len == 0:
      let marked = decl.markedRegistration(refs, origin, direction)
      if op in ["writeFlag", "readFlag"]:
        result = createTree()
        if marked: result.addSubtree anchor
        else: result.addIdent "int"
        return
      # Only explicit overloads supply a site. Never authorize a body based
      # on structural concept satisfaction alone.
      if anchor.kind == StrLit and anchor.stringValue == "" and not marked:
        bad(model, "missing " & direction & " registration for " & spelling(decl.name))
    if decl.body.typeKind != ObjectT: bad(arg, "expected an object or ref object")
    if decl.genericHead.hasMore:
      let head = decl.genericHead.symId
      if not findDecl(defs, head).hasMore and head notin missing: missing.add head
    hierarchy.add decl
    requestSelectors(decl.body, defs, missing)
    arg = decl.body.firstChild
  if missing.len != 0: return needTypes(missing)
  if anchor.kind != StrLit: bad(input, "expected registration site")
  let schema = analyze(model, defs, hierarchy, origin, direction, anchor.stringValue)
  result = createTree()
  result.generate(schema, writing)

try: saveTree expand(loadPluginInput(), loadTypeDefinitions())
except SchemaError as e: saveTree errorTree(e.msg, e.where)
