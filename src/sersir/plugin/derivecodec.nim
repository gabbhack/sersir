## Typed plugin: register explicit overloads, decide marker constraints, or
## instantiate one codec body. All requests use Nimony's declaration cache.
import plugins, schema, generate, markers

proc markerModule(): string =
  # Match our pragmas by symbol owner, not by spelling at the use site.
  var marker = createTree()
  marker.bindSym "serde"
  result = moduleId(snapshot(marker).symText)

proc registerModels(input, defs: NifCursor; op: string): NifBuilder {.raises: SchemaError.} =
  var models: seq[NifCursor] = @[]
  var missing: seq[SymId] = @[]
  var arg = callArgs(input)
  while arg.hasMore:
    if arg.kind != Symbol: bad(arg, "expected a named object type")
    for m in models:
      if m.symId == arg.symId: bad(arg, "duplicate model " & spelling(arg))
    models.add arg
    if not findDecl(defs, arg.symId).hasMore: missing.add arg.symId
    skip arg
  if models.len == 0: bad(input, "expected at least one model")
  if missing.len != 0: return needTypes(missing)
  result = createTree()
  result.withTree StmtsS, input.info:
    for model in models:
      let node = findTypeDecl(defs, model.symId)
      if not node.hasMore: bad(model, "expected an object type")
      let decl = node.asTypeDecl
      if decl.body.typeKind notin {ObjectT, RefT} and decl.body.kind != Symbol:
        bad(model, "expected an object or ref object")
      result.register(model, decl, op != "deriveDeserialize", op != "deriveSerialize")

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

proc expand(input, defs: NifCursor): NifBuilder {.raises: SchemaError.} =
  let op = pluginName(input)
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
  while arg.kind != DotToken:
    if arg.typeKind == RefT: arg = arg.firstChild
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
    if op in ["writeFlag", "readFlag"]:
      result = createTree()
      result.addIdent(if decl.marked(origin, direction): "bool" else: "int")
      return
    if decl.body.typeKind != ObjectT: bad(arg, "expected an object or ref object")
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
