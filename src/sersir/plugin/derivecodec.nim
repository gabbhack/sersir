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
  let n = findDecl(defs, typ.symId)
  if not n.hasMore:
    if typ.symId notin missing: missing.add typ.symId
    return
  if n.stmtKind != TypeS: return
  let d = n.asTypeDecl
  if d.genericHead.hasMore:
    discard d.requestGeneric(defs, missing)
  if d.body.kind == Symbol or d.body.typeKind in {RefT, ArrayT, TupleT}:
    requestChildTypes(d.body, defs, visited, missing)
    return
  if d.isStdContainer:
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
  # Request enum tag types for else-arm completion and untagged selector checks.
  if node.stmtKind == CaseS:
    let tag = node.firstChild.asLocal.typ
    if tag.kind == Symbol and not findDecl(defs, tag.symId).hasMore and tag.symId notin missing:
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
    if decl.body.typeKind in {ArrayT, TupleT}:
      requestBoundaryType(decl.body, defs, origin, direction, visited, flatVisited, missing, boundaryVisited)
      return
    if decl.isStdContainer:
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

proc checkVia(input, defs: NifCursor; origin: string): NifBuilder {.raises: SchemaError.} =
  var arg = callArgs(input)
  let wireTuple = arg
  skip arg
  let label = arg.stringValue
  skip arg
  let path = arg.stringValue
  skip arg
  let rootName = arg.stringValue
  skip arg
  let client = arg.stringValue
  skip arg
  let direction = arg.stringValue
  skip arg
  let visitedText = arg.stringValue
  skip arg
  let checkPair = arg.tagText == "true"
  skip arg
  let publicBoundary = arg.tagText == "true"
  let wire = if wireTuple.typeKind == TupleT: wireTuple.firstChild else: wireTuple
  var visitedNames: seq[string] = if visitedText == "": @[] else: visitedText.split(',')
  var childVisited, bSeen, flatVisited, missing: seq[SymId] = @[]
  var bVisited: seq[BoundaryKey] = @[]
  requestChildTypes(wire, defs, childVisited, missing)
  if publicBoundary:
    requestBoundaryType(wire, defs, origin, direction, bSeen, flatVisited, missing, bVisited)
  if missing.len != 0: return needTypes(missing)
  var seenAlias: seq[SymId] = @[]
  checkFieldAliases(wire, defs, origin, seenAlias)
  if checkPair:
    var seenPair: seq[SymId] = @[]
    checkNestedPair(wire, input, defs, origin, rootName, label, seenPair)
  var nestedVia: seq[ViaCheck] = @[]
  if publicBoundary:
    checkBoundaryType(wire, defs, origin, direction, path, visitedNames, nestedVia)
  if nestedVia.len > 0:
    var b = Bindings(client: client)
    var stmts = createTree()
    stmts.withTree StmtsS, input.info:
      for vc in nestedVia:
        let nextWire = b.typeRef(vc.wire, vc.opts, "via")
        stmts.withTree CallS, input.info:
          stmts.bindSym "ssCheckVia"
          stmts.openTree("tup", input.info)
          stmts.addSubtree nextWire
          stmts.closeTree()
          stmts.addStrLit vc.opts.label
          stmts.addStrLit vc.path
          stmts.addStrLit vc.rootName
          stmts.addStrLit client
          stmts.addStrLit direction
          stmts.addStrLit visitedNames.join(",")
          if vc.checkPair:
            stmts.withTree TrueX, input.info: discard
          else:
            stmts.withTree FalseX, input.info: discard
          if vc.publicBoundary:
            stmts.withTree TrueX, input.info: discard
          else:
            stmts.withTree FalseX, input.info: discard
    result = createTree()
    result.bindBody(b, snapshot(stmts))
    return
  result = createTree()
  result.withTree StmtsS, input.info: discard

proc expand(input, defs: NifCursor): NifBuilder {.raises: SchemaError.} =
  let op = pluginName(input)
  if op == "ssHasMarker": return hasMarker(input)
  if op == "ssCheckViaCycle": return checkViaCycle(input, defs, markerModule())
  if op == "ssCheckVia": return checkVia(input, defs, markerModule())
  if op == "ssCheckBinding": return checkBinding(input, defs)
  if op == "ssBindExpr": return resolveExpr(input, defs)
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
  let site = anchor.stringValue
  let mode = hierarchy[0].declaredMode(origin)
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
