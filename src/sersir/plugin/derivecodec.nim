{.feature: "staticContracts".}
## Typed plugin: register explicit overloads, decide marker constraints, or
## instantiate one codec body. All requests use Nimony's declaration cache.
import plugins, schema, plan, generate, markers, binding, forwarding
import std/strutils

proc markerModule(): string =
  # Match our pragmas by symbol owner, not by spelling at the use site.
  var marker = createTree()
  marker.bindSym "serde"
  result = moduleId(snapshot(marker).symText)

proc markedRegistration(source: TypeDecl; refs: int; origin, direction: string): bool =
  # The marker belongs to the nominal type, not every reference to its
  # fields. Only `ref object` has a reference in the declaration itself.
  refs == ord(source.innerObject) and source.marked(origin, direction)

proc registrationAlias(decl, source: TypeDecl): bool =
  if decl.body.typeKind != RefT:
    # `Alias = Payload` or `Alias[T] = Payload[T]`.
    return decl.body.kind == Symbol or decl.body.typeKind == AtT
  # Only `ref object` owns the compiler-generated inner declaration.
  source.name.symId.symBasename != decl.name.symId.symBasename & ".Obj" or
    source.sourceModule != decl.sourceModule

proc registration(input: NifCursor; op: string): NifBuilder =
  # Nimony can erase a specialized alias, with or without a ref.
  # Ask sem for both the actual overload type and the named declaration.
  var bindings = default(Bindings)
  var call = createTree()
  call.withTree CallS, input.info:
    call.withTree CchoiceX, input.info:
      bindings.protect(call, input.info)
      call.bindSym "ssRegister"
    call.addStrLit op
    var arg = callArgs(input)
    while arg.hasMore:
      call.addSubtree arg
      let model = arg.ungroup
      if model.exprKind == AtX: call.addSubtree model.firstChild
      else: call.addStrLit ""
      skip arg
  result = createTree()
  result.bindBody(bindings, snapshot(call))

proc registerModels(input, defs: NifCursor): NifBuilder {.raises: SchemaError.} =
  var models: seq[tuple[typ, name, head: NifCursor]] = @[]
  var missing: seq[SymId] = @[]
  var arg = callArgs(input)
  let op = arg.stringValue
  let origin = markerModule()
  skip arg
  while arg.hasMore:
    # A specialized ref object arrives as (ref Instance (notnil)), not
    # as a symbol. Keep the original argument for the emitted signature.
    let name = if arg.typeKind == RefT: arg.firstChild else: arg
    if name.kind != Symbol: bad(arg, "expected a named object type")
    for m in models:
      if m.typ.kind == arg.kind and m.name.symId == name.symId: bad(arg, "duplicate model " & spelling(name))
    let typ = arg
    skip arg
    # Prefer the written family for specializations. A bare `ref T` has
    # no declaration of its own; its target is not an alias.
    let head = if arg.kind == Symbol or typ.typeKind == RefT: arg else: name
    models.add (typ: typ, name: name, head: head)
    if not findDecl(defs, name.symId).hasMore and name.symId notin missing: missing.add name.symId
    if head.kind == Symbol and head.symId != name.symId and head.symId notin missing and
        not findDecl(defs, head.symId).hasMore:
      missing.add head.symId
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
      var source = target
      if target.genericHead.hasMore:
        let head = target.genericHead.symId
        let definition = findTypeDecl(defs, head)
        if not definition.hasMore: return needTypes(head)
        source = definition.asTypeDecl
      if entry.head.kind == Symbol:
        var owner = decl
        if entry.head.symId != model.symId:
          let named = findTypeDecl(defs, entry.head.symId)
          if not named.hasMore: bad(entry.head, "expected a named object type")
          owner = named.asTypeDecl
        if owner.registrationAlias(source):
          owner.checkAlias(origin, refs > 0)
          if owner.body.kind == Symbol or owner.body.typeKind == AtT or source.innerObject:
            bad(model, "cannot register alias " & spelling(owner.name) & "; declare serialization on " &
                typeDisplayName(source))
          # Registering a narrowed alias as a family would cover unrelated arguments.
          if refs > 0 and decl.isGeneric:
            bad(model, "generic ref alias " & spelling(model) & "; register a concrete specialization")
      if target.body.typeKind != ObjectT:
        bad(model, "expected an object or ref object: " & spelling(model))
      if input.info.filePath == "" or input.info.filePath != source.name.info.filePath:
        bad(model, "cannot register foreign type " & typeDisplayName(source) &
            " outside its declaring module; declare serialization on the owner type, or use a local wrapper or custom codec")
      var hierarchy = @[target]
      var base = target.recordBase
      var baseSeen = seen
      while base.kind != DotToken:
        if base.kind != Symbol: bad(base, "expected a nominal base type")
        if base.symId in baseSeen: bad(base, "cyclic base type")
        baseSeen.add base.symId
        let next = findTypeDecl(defs, base.symId)
        if not next.hasMore: return needTypes(base.symId)
        let baseDecl = next.asTypeDecl
        if baseDecl.body.kind == Symbol or baseDecl.body.typeKind == RefT:
          base = baseDecl.body
          if base.typeKind == RefT: base = base.firstChild
          continue
        if baseDecl.body.typeKind != ObjectT: break
        if baseDecl.genericHead.hasMore and not findTypeDecl(defs, baseDecl.genericHead.symId).hasMore:
          return needTypes(baseDecl.genericHead.symId)
        hierarchy.add baseDecl
        base = baseDecl.recordBase
      let writing = op != "deriveDeserialize"
      let reading = op != "deriveSerialize"
      let targetName = target.sourceName
      let opts = options(source.pragmas, targetName, origin, true)
      let aliasName = if entry.head.kind == Symbol: spelling(entry.head) else: spelling(model)
      if writing and not opts.output.enabled:
        if decl.name.symId != target.name.symId: decl.requireRecord(defs, "serialize", aliasName)
        for h in hierarchy:
          let via = if h.name.symId == target.name.symId: aliasName else: targetName
          h.requireRecord(defs, "serialize", via)
      if reading and not opts.input.enabled:
        if decl.name.symId != target.name.symId: decl.requireRecord(defs, "deserialize", aliasName)
        for h in hierarchy:
          let via = if h.name.symId == target.name.symId: aliasName else: targetName
          h.requireRecord(defs, "deserialize", via)
      if writing and source.markedRegistration(refs, origin, "serialize"):
        bad(model, "duplicate serialize registration for " & typeDisplayName(source))
      if reading and source.markedRegistration(refs, origin, "deserialize"):
        bad(model, "duplicate deserialize registration for " & typeDisplayName(source))
      if refs == ord(source.innerObject) and source.hasOwnerMarker(origin):
        bad(model, "duplicate owner registration for " & typeDisplayName(source) &
            "; use a single marker on the declaration")
      result.register(entry.typ, input.info, decl, target, source, refs, writing, reading)

proc requestGeneric(decl: TypeDecl; defs: NifCursor; missing: var seq[SymId]): NifCursor =
  result = default(NifCursor)
  if decl.genericHead.hasMore:
    let head = decl.genericHead.symId
    result = findTypeDecl(defs, head)
    if not result.hasMore and head notin missing: missing.add head

proc requestChildTypes(typ, defs: NifCursor; visited, missing: var seq[SymId]) =
  if typ.typeKind == RefT:
    requestChildTypes(typ.firstChild, defs, visited, missing)
    return
  if typ.typeKind == ArrayT:
    for child in typ.children: requestChildTypes(child, defs, visited, missing)
    return
  if typ.typeKind == TupleT:
    for child in typ.children:
      if child.otherKind in {FldU, GfldU}:
        requestChildTypes(child.asLocal.typ, defs, visited, missing)
      elif child.kind == TagLit and child.tagText == "kv":
        var v = child.firstChild
        skip v
        if v.hasMore: requestChildTypes(v, defs, visited, missing)
      else:
        requestChildTypes(child, defs, visited, missing)
    return
  if typ.kind != Symbol or typ.symId in visited: return
  visited.add typ.symId
  let n = findTypeDecl(defs, typ.symId)
  if not n.hasMore:
    if typ.symId notin missing: missing.add typ.symId
    return
  let d = n.asTypeDecl
  if d.body.kind == Symbol or d.body.typeKind == RefT:
    requestChildTypes(d.body, defs, visited, missing)
    return
  if d.genericHead.hasMore:
    discard d.requestGeneric(defs, missing)
    if d.genericHead.symId.symBasename in ["seq", "Opt", "Table"]:
      var arg = d.genericHead
      skip arg
      while arg.hasMore:
        requestChildTypes(arg, defs, visited, missing)
        skip arg

proc requestFields(node, defs, generic: NifCursor; origin: string; visited, childVisited, missing: var seq[SymId]) =
  # Batch each frontier of structural fields. Ordinary values (including
  # recursive ones) still go through their open codec, never this walk.
  if node.otherKind in {FldU, GfldU}:
    let local = node.asLocal
    if local.flattened(generic, origin):
      var arg = local.typ
      while arg.kind == Symbol and arg.symId notin visited:
        visited.add arg.symId
        let n = findTypeDecl(defs, arg.symId)
        if not n.hasMore:
          if arg.symId notin missing: missing.add arg.symId
          break
        let decl = n.asTypeDecl
        let head = decl.requestGeneric(defs, missing)
        arg = decl.body
        if arg.typeKind == ObjectT:
          requestFields(arg, defs, head, origin, visited, childVisited, missing)
          arg = decl.recordBase
    else:
      requestChildTypes(local.typ, defs, childVisited, missing)
  # An else arm needs the enum members not mentioned in the explicit arms.
  if node.stmtKind == CaseS:
    let tag = node.firstChild.asLocal.typ
    if tag.kind == Symbol:
      for arm in node.children:
        if arm.otherKind == ElseU and not findDecl(defs, tag.symId).hasMore and tag.symId notin missing:
          missing.add tag.symId
  if node.typeKind == ObjectT or node.stmtKind in {CaseS, StmtsS} or node.otherKind in {OfU, ElseU}:
    for child in node.children: requestFields(child, defs, generic, origin, visited, childVisited, missing)

proc requestBoundaryType(typ, defs: NifCursor; origin, direction: string;
                         visited, flatVisited, missing: var seq[SymId];
                         boundaryVisited: var seq[BoundaryKey])

proc requestBoundaryFields(node, defs, generic: NifCursor; origin, direction: string;
                           visited, flatVisited, missing: var seq[SymId];
                           boundaryVisited: var seq[BoundaryKey]) =
  if node.otherKind in {FldU, GfldU}:
    let f = node.asLocal
    if f.flattened(generic, origin):
      var arg = f.typ
      var seenFlat: seq[SymId] = @[]
      while arg.kind == Symbol and arg.symId notin seenFlat:
        seenFlat.add arg.symId
        let n = findDecl(defs, arg.symId)
        if not n.hasMore:
          if arg.symId notin missing: missing.add arg.symId
          break
        if n.stmtKind != TypeS: break
        let decl = n.asTypeDecl
        let head = decl.requestGeneric(defs, missing)
        if decl.body.kind == Symbol:
          arg = decl.body
          continue
        if decl.body.typeKind == ObjectT:
          requestBoundaryFields(decl.body, defs, head, origin, direction, visited, flatVisited, missing, boundaryVisited)
          arg = decl.recordBase
        else: break
    else:
      requestBoundaryType(f.typ, defs, origin, direction, visited, flatVisited, missing, boundaryVisited)
  elif node.typeKind == ObjectT or node.stmtKind in {CaseS, StmtsS} or node.otherKind in {OfU, ElseU}:
    for child in node.children:
      requestBoundaryFields(child, defs, generic, origin, direction, visited, flatVisited, missing, boundaryVisited)

proc requestBoundaryType(typ, defs: NifCursor; origin, direction: string;
                         visited, flatVisited, missing: var seq[SymId];
                         boundaryVisited: var seq[BoundaryKey]) =
  if typ.typeKind == ArrayT:
    requestBoundaryType(typ.firstChild, defs, origin, direction, visited, flatVisited, missing, boundaryVisited)
    return
  if typ.typeKind == TupleT:
    for child in typ.children:
      if child.otherKind in {FldU, GfldU}:
        requestBoundaryType(child.asLocal.typ, defs, origin, direction, visited, flatVisited, missing, boundaryVisited)
      elif child.kind == TagLit and child.tagText == "kv":
        var v = child.firstChild
        skip v
        if v.hasMore:
          requestBoundaryType(v, defs, origin, direction, visited, flatVisited, missing, boundaryVisited)
      else:
        requestBoundaryType(child, defs, origin, direction, visited, flatVisited, missing, boundaryVisited)
    return
  var arg = typ
  var refs = 0
  var seenAliases: seq[SymId] = @[]
  while arg.kind != DotToken:
    if arg.typeKind == RefT:
      inc refs
      arg = arg.firstChild
      continue
    if arg.kind != Symbol or arg.symId in seenAliases: return
    seenAliases.add arg.symId
    let n = findDecl(defs, arg.symId)
    if not n.hasMore:
      if arg.symId notin missing: missing.add arg.symId
      return
    if n.stmtKind != TypeS: return
    let decl = n.asTypeDecl
    let head = decl.requestGeneric(defs, missing)
    if decl.body.kind == Symbol or decl.body.typeKind == RefT:
      arg = decl.body
      continue
    if decl.isBoundaryContainer:
      var elem = decl.genericHead
      skip elem
      while elem.hasMore:
        requestBoundaryType(elem, defs, origin, direction, visited, flatVisited, missing, boundaryVisited)
        skip elem
      return
    if decl.body.typeKind != ObjectT: return
    if not decl.markedRegistration(refs, origin, direction): return
    let key: BoundaryKey = (sym: decl.name.symId, refs: refs)
    if key in boundaryVisited: return
    boundaryVisited.add key
    var cur = decl
    var curHead = head
    var seenBases: seq[SymId] = @[decl.name.symId]
    var childSeen: seq[SymId] = @[]
    while true:
      if not cur.badStorage(defs).hasMore:
        requestFields(cur.body, defs, curHead, origin, flatVisited, childSeen, missing)
        requestBoundaryFields(cur.body, defs, curHead, origin, direction, visited, flatVisited, missing, boundaryVisited)
      var baseArg = cur.recordBase
      if baseArg.typeKind == RefT: baseArg = baseArg.firstChild
      if baseArg.kind != Symbol or baseArg.symId in seenBases: break
      seenBases.add baseArg.symId
      let bn = findDecl(defs, baseArg.symId)
      if not bn.hasMore:
        if baseArg.symId notin missing: missing.add baseArg.symId
        break
      if bn.stmtKind != TypeS: break
      var bdecl = bn.asTypeDecl
      while bdecl.body.kind == Symbol or bdecl.body.typeKind == RefT:
        var nextSym = bdecl.body
        if nextSym.typeKind == RefT: nextSym = nextSym.firstChild
        if nextSym.kind != Symbol or nextSym.symId in seenBases: break
        seenBases.add nextSym.symId
        let nn = findDecl(defs, nextSym.symId)
        if not nn.hasMore:
          if nextSym.symId notin missing: missing.add nextSym.symId
          return
        if nn.stmtKind != TypeS: return
        bdecl = nn.asTypeDecl
      if bdecl.body.typeKind != ObjectT: break
      cur = bdecl
      curHead = cur.requestGeneric(defs, missing)
    return

proc expand(input, defs: NifCursor): NifBuilder {.raises: SchemaError.} =
  let op = pluginName(input)
  if op == "ssHasMarker": return hasMarker(input)
  if op == "ssCheckBinding": return checkBinding(input, defs)
  if op == "ssBindExpr": return resolveExpr(input, defs)
  if op in ["deriveSerde", "deriveSerialize", "deriveDeserialize"]:
    return registration(input, op)
  if op == "ssRegister": return registerModels(input, defs)
  # A structural tuple has no nominal owner to contribute attached
  # overloads. Keep both the model and the body operands structural.
  let request = callArgs(input)
  let model = if request.typeKind == TupleT: request.firstChild else: request
  var anchor = request
  skip anchor
  if op in ["ssWriteBody", "ssReadBody", "ssReadBodyWith"]:
    # The model can be concrete before the adapter. Do not select field
    # operations until both are known. The final tuple carries the adapter type.
    var adapterType = anchor
    let skips = if op == "ssReadBodyWith": 4 else: 3 # site, [hints,] context, operand pair
    for i in 0 ..< skips: skip adapterType
    let adapter = adapterType.firstChild
    if adapter.kind == Symbol:
      let ad = findDecl(defs, adapter.symId)
      if not ad.hasMore: return needTypes(adapter.symId)
      if isTypevarDecl(ad): return deferExpansion()
  let origin = markerModule()
  let dump = op == "ssPlanDump"
  let writing = op in ["writeFlag", "ssWriteBody"]
  let direction = if writing: "serialize" else: "deserialize"
  var hierarchy: seq[TypeDecl] = @[]
  var seen, visited, childVisited, missing: seq[SymId] = @[]
  var arg = model
  var refs = 0
  var outerExported = false
  while arg.kind != DotToken:
    if arg.typeKind == RefT:
      if hierarchy.len == 0: inc refs
      arg = arg.firstChild
    if arg.kind != Symbol: bad(arg, "expected a nominal type")
    if arg.symId in seen: bad(arg, "cyclic base type")
    seen.add arg.symId
    let n = findDecl(defs, arg.symId)
    if not n.hasMore:
      if arg.symId notin missing: missing.add arg.symId
      break
    if isTypevarDecl(n): return deferExpansion()
    let decl = n.asTypeDecl
    if decl.body.typeKind == RefT or decl.body.kind == Symbol:
      var targetSym = decl.body
      if targetSym.typeKind == RefT:
        targetSym = targetSym.firstChild
        if targetSym.typeKind == AtT: targetSym = targetSym.firstChild
      let isRefObj = decl.body.typeKind == RefT and targetSym.kind == Symbol and
        targetSym.symId.symBasename == decl.name.symId.symBasename & ".Obj"
      if not isRefObj:
        decl.checkAlias(origin, decl.body.typeKind == RefT)
      discard decl.requestGeneric(defs, missing)
      if hierarchy.len == 0 and decl.isExportedDecl(defs): outerExported = true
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
      if not dump and anchor.kind == StrLit and anchor.stringValue == "" and not marked:
        bad(model, "missing " & direction & " registration for " & typeDisplayName(decl))
    if decl.body.typeKind != ObjectT: bad(arg, "expected an object or ref object")
    hierarchy.add decl
    let head = decl.requestGeneric(defs, missing)
    if hierarchy.len == 1 and decl.isExportedDecl(defs): outerExported = true
    if not decl.badStorage(defs).hasMore:
      requestFields(decl.body, defs, head, origin, visited, childVisited, missing)
    arg = decl.recordBase
  if missing.len != 0: return needTypes(missing)
  if hierarchy.len == 0: bad(input, "expected a model declaration")
  if dump:
    let mode = hierarchy[0].declaredMode(origin)
    let hintText = if anchor.kind == StrLit: anchor.stringValue else: ""
    let hints = parseHints(hintText, anchor)
    let schema = analyze(model, defs, hierarchy, origin, direction, "", mode, outerExported, refs)
    let compiled = buildPlan(schema, hints)
    result = createTree()
    result.addStrLit dumpPlan(compiled, not hints.semanticOnly)
    return
  if anchor.kind != StrLit: bad(input, "expected registration site")
  var site = anchor.stringValue
  var mode = PairedMode
  if site == "":
    mode = hierarchy[0].declaredMode(origin)
  elif site.startsWith("paired:"):
    mode = PairedMode
    site = site[7 .. ^1]
  elif site.startsWith("write:"):
    mode = WriteOnlyMode
    site = site[6 .. ^1]
  elif site.startsWith("read:"):
    mode = ReadOnlyMode
    site = site[5 .. ^1]
  var hints = default(PlanHints)
  if op == "ssReadBodyWith":
    skip anchor
    if anchor.kind != StrLit: bad(anchor, "expected plan strategy hints")
    hints = parseHints(anchor.stringValue, anchor)
  # The compiler owns the CodecSite[T] instance in the specializing
  # module. Reuse its module suffix; no import-name lookup is needed.
  skip anchor
  if anchor.kind != Symbol: bad(input, "expected instantiation module")
  let client = moduleId(anchor.symText)
  let publicBoundary = outerExported or (client != hierarchy[0].sourceModule)
  if publicBoundary:
    var bVisited: seq[BoundaryKey] = @[(sym: hierarchy[0].name.symId, refs: refs)]
    var bSeen: seq[SymId] = @[]
    for decl in hierarchy:
      let head = decl.requestGeneric(defs, missing)
      if not decl.badStorage(defs).hasMore:
        requestBoundaryFields(decl.body, defs, head, origin, direction, bSeen, visited, missing, bVisited)
    if missing.len != 0: return needTypes(missing)
  let schema = analyze(model, defs, hierarchy, origin, direction, site, mode, publicBoundary, refs)
  let compiled = buildPlan(schema, hints)
  let path = schema.forwarding(hierarchy[0].name.symId, refs, defs, origin, direction, missing)
  if missing.len != 0: return needTypes(missing)
  result = createTree()
  skip anchor
  let operands = anchor
  # Splice the original symbols, not a runtime pair. In particular, reading
  # must initialize the caller's result and advance the actual adapter.
  if operands.exprKind != TupconstrX: bad(operands, "expected adapter and value tuple")
  var value = operands.firstChild
  skip value # tuple type
  let adapter = value
  skip value
  if adapter.kind != Symbol or value.kind != Symbol: bad(operands, "expected argument symbols")
  result.generate(schema, compiled, writing, client, path, adapter.symId, value.symId)

try: saveTree expand(loadPluginInput(), loadTypeDefinitions())
except SchemaError as e: saveTree errorTree(e.msg, e.where)
