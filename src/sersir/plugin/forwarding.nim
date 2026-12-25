{.feature: "staticContracts".}
## Only transparent forwarding and a present std/opt can revisit the
## same value without consuming it. Check the concrete declarations first;
## only a closed path needs overload resolution in the client.
import plugins, schema, markers, binding
import std/strutils
from std/opt import Opt

type
  ForwardPath* = object
    steps*: seq[ForwardStep]
    optional*: bool
  Identity = tuple[name: SymId, refs: int]

proc isOpt(decl: TypeDecl): bool =
  if not decl.genericHead.hasMore: return false
  var t = createTree()
  t.bindSym "Opt"
  result = decl.genericHead.symId == snapshot(t).symId

proc resolve(typ, defs: NifCursor; missing: var seq[SymId]; refs: var int): seq[TypeDecl] =
  # Resolve aliases before comparing concrete symbols. Do not equate
  # a reference with its target, or an instance with its generic head.
  result = @[]
  var arg = typ
  var seen: seq[SymId] = @[]
  while arg.kind != DotToken:
    if arg.typeKind == RefT:
      if result.len == 0: inc refs
      arg = arg.firstChild
    if arg.kind != Symbol or arg.symId in seen: return @[]
    seen.add arg.symId
    let node = findTypeDecl(defs, arg.symId)
    if not node.hasMore:
      missing.add arg.symId
      return @[]
    let decl = node.asTypeDecl
    arg = decl.body
    if arg.kind == Symbol or arg.typeKind == RefT: continue
    if arg.typeKind != ObjectT: return @[]
    result.add decl
    arg = decl.recordBase

proc forwarding*(root: Schema; self: SymId; refs: int; defs: NifCursor; origin, direction: string;
                 missing: var seq[SymId]): ForwardPath =
  result = ForwardPath()
  if not root.opts.transparent: return
  # A finite-sized recursive type must pass through a reference. Check
  # direct cycles at a ref wrapper, optional ones at the Opt field itself.
  let reading = direction == "deserialize"
  if refs == 0 and not reading: return
  let start: Identity = (self, refs)
  var seen = @[start]
  var path = ForwardPath()
  var field = root.layouts[RootLayout].fields[root.participant].step(reading)
  while field.decl.typ.hasMore:
    let typ = field.decl.typ
    if path.steps.len == 0 and refs == 0 and typ.kind != Symbol: return
    path.steps.add ensureMove(field)
    var depth = 0
    let hierarchy = resolve(typ, defs, missing, depth)
    if hierarchy.len == 0: return
    let decl = hierarchy[0]
    let key: Identity = (decl.name.symId, depth)
    if key == start: return path
    if key in seen: return # A cycle further down gets its own check.
    seen.add key
    if depth == 0 and decl.isOpt:
      # An option ends a write. On input the adapter may only peek.
      # Guard the wrapper that actually calls the Opt reader.
      if not reading or (path.steps.len > 1 and not path.optional): return
      path.optional = true
      var payload = decl.genericHead
      skip payload
      field = ForwardStep(decl: Local(typ: payload))
    else:
      if (refs == 0 and not path.optional) or decl.pragmas.kind == DotToken: return
      for part in hierarchy:
        if part.genericHead.hasMore and not findDecl(defs, part.genericHead.symId).hasMore:
          missing.add part.genericHead.symId
      if missing.len != 0: return
      field = forwardedField(typ, defs, hierarchy, origin, direction)

proc hasMarker*(input: NifCursor): NifBuilder =
  # `typed` gives the selected specialization. Ask sem for its signature,
  # including custom pragmas. The generator binds the untyped marker to
  # a library symbol; carry that exact symbol through both plugin calls.
  let arg = callArgs(input)
  var marker = arg
  skip marker
  result = createTree()
  if arg.exprKind == CallX and arg.firstChild.kind == Symbol:
    result.withTree CallX, input.info:
      result.bindSym "ssHasMarker"
      result.withTree CallX, input.info:
        result.bindSym "typeof"
        result.addSubtree arg.firstChild
      result.addSubtree marker
    return
  if arg.typeKind == ProctypeT and marker.kind == Symbol:
    let sym = marker.symId
    for part in arg.children:
      if part.otherKind == PragmasU:
        for p in part.children:
          if p.tagText == "pragma" and p.firstChild.kind == Symbol and p.firstChild.symId == sym:
            result.withTree TrueX, input.info: discard
            return
  result.withTree FalseX, input.info: discard

proc checkViaCycle*(input, defs: NifCursor; origin: string): NifBuilder {.raises: SchemaError.} =
  ## Statically reject non-progressing `via` (and `via` + `transparent` + `Opt`)
  ## chains across one or more hops without instantiating an infinite cycle.
  var arg = callArgs(input)
  let wireTuple = arg
  skip arg
  let label = arg.stringValue
  skip arg
  let client = arg.stringValue
  skip arg
  let direction = arg.stringValue
  skip arg
  let visitedText = arg.stringValue
  skip arg
  let sawVia = arg.tagText == "true"
  var visited: seq[string] = if visitedText == "": @[] else: visitedText.split(',')
  var cur = if wireTuple.typeKind == TupleT: wireTuple.firstChild else: wireTuple
  var missing: seq[SymId] = @[]
  while cur.hasMore:
    var refs = 0
    var seenAlias: seq[SymId] = @[]
    var decl = default(TypeDecl)
    var foundObj = false
    var peeledOpt = false
    var walk = cur
    while walk.kind != DotToken:
      if walk.typeKind == RefT:
        inc refs
        walk = walk.firstChild
        continue
      if walk.kind != Symbol or walk.symId in seenAlias: break
      seenAlias.add walk.symId
      let node = findDecl(defs, walk.symId)
      if not node.hasMore:
        if walk.symId notin missing: missing.add walk.symId
        return needTypes(missing)
      if node.stmtKind != TypeS: break
      let td = node.asTypeDecl
      if td.body.kind == Symbol or td.body.typeKind == RefT:
        walk = td.body
        continue
      if refs == 0 and td.isOpt:
        var payload = td.genericHead
        skip payload
        cur = payload
        peeledOpt = true
        break
      if td.body.typeKind == ObjectT:
        decl = td
        foundObj = true
      break
    if peeledOpt: continue
    if not foundObj: break
    let key = $refs & ":" & decl.name.symId.symText
    if key in visited:
      if sawVia:
        bad(input, "cyclic via conversion on " & label & "; wire type chain does not make progress")
      break
    visited.add key
    if decl.genericHead.hasMore and not findTypeDecl(defs, decl.genericHead.symId).hasMore:
      return needTypes(decl.genericHead.symId)
    var opts = default(Options)
    try:
      opts = options(decl.pragmas, typeDisplayName(decl), origin, true)
    except SchemaError:
      break
    if opts.viaWire.hasMore:
      opts.source = decl.sourceModule
      if decl.genericHead.hasMore:
        let head = findTypeDecl(defs, decl.genericHead.symId)
        if head.hasMore:
          var instance = decl.genericHead
          skip instance
          opts.specialize(head, instance)
      var b = Bindings(client: client)
      let nextWire = b.typeRef(opts.viaWire, opts, "via")
      var callTree = createTree()
      callTree.withTree CallS, input.info:
        callTree.bindSym "ssCheckViaCycle"
        callTree.openTree("tup", input.info)
        callTree.addSubtree nextWire
        callTree.closeTree()
        callTree.addStrLit label
        callTree.addStrLit client
        callTree.addStrLit direction
        callTree.addStrLit visited.join(",")
        callTree.withTree TrueX, input.info: discard
      result = createTree()
      result.bindBody(b, snapshot(callTree))
      return
    if opts.transparent:
      var depth = 0
      let hierarchy = resolve(cur, defs, missing, depth)
      if missing.len != 0: return needTypes(missing)
      for part in hierarchy:
        if part.genericHead.hasMore and not findDecl(defs, part.genericHead.symId).hasMore:
          missing.add part.genericHead.symId
      if missing.len != 0: return needTypes(missing)
      let nextStep = forwardedField(cur, defs, hierarchy, origin, direction)
      if not nextStep.decl.typ.hasMore: break
      cur = nextStep.decl.typ
      continue
    break
  result = createTree()
  result.withTree StmtsS, input.info: discard
