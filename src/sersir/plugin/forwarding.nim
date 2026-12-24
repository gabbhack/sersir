## Only transparent forwarding and a present std/opt can revisit the
## same value without consuming it. Check the concrete declarations first;
## only a closed path needs overload resolution in the client.
import plugins, schema, markers
from std/opt import Opt

type
  ForwardPath* = object
    steps*: seq[Field]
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
  var field = root.layouts[RootLayout].fields[root.participant]
  while field.decl.typ.hasMore:
    let hook = if reading: field.opts.reader else: field.opts.writer
    let conversion = if reading: field.opts.fromHook else: field.opts.intoHook
    if hook.hasMore or conversion.hasMore or field.opts.codec.hasMore: return
    let typ = field.decl.typ
    if path.steps.len == 0 and refs == 0 and typ.kind != Symbol: return
    path.steps.add field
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
      field = Field(decl: Local(typ: payload))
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
