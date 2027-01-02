{.feature: "staticContracts".}
## Pragma arguments are syntax, not typed expressions. Keep a closed grammar
## here. Only sem chooses overloads and types; never look up a free name in
## the client or pass an unrecognized subtree through unchanged.
import plugins, schema, markers, anchors
import std/[cmdline, os, strutils]
from std/opt import Opt
from "../gear2/modnames" import uhashBase36
from nifcore import pool
from nifcoreparse import peekRootInfo
from nifreader import nil

type
  OwnerOp = tuple[owner, file, op: string; info: LineInfo; query: QueryId]
  Bindings* = object
    client*: string
    anchor: string
    imports: seq[Scope]
    symImports: seq[string]
    opImports: seq[OwnerOp]
    prelude, addresses, checks: seq[NifCursor]
    queries: Pool[QueryId, NifCursor]
    receivers: Pool[ReceiverId, NifCursor]
  Scope = object
    module, owner, file, label, role: string
    info: LineInfo

proc `=copy`(dest: var Bindings; src: Bindings) {.error.}
proc `=dup`(src: Bindings): Bindings {.error.}

proc optModule(): string =
  var marker = createTree()
  marker.bindSym "Opt"
  moduleId(snapshot(marker).symText)

proc systemModule(): string =
  var marker = createTree()
  marker.bindSym "int"
  moduleId(snapshot(marker).symText)

func alias(owner: string): string = "ssModule" & owner

func filename(info: LineInfo): string =
  let path = info.filePath
  path[max(path.rfind('/'), path.rfind('\\')) + 1 .. ^1]

proc moduleSource(owner: string; declaration: NifCursor): LineInfo =
  # An include keeps the fragment's path. Nimony's parsedPath gives us
  # the enclosing module root even while sem is still checking it.
  let cwd = try: getCurrentDir() except ErrorCode: return declaration.info
  let base = parentDir(paramStr(1)) / (owner & "." & uhashBase36(cwd))
  for suffix in [".p.nif", ".pc.nif"]:
    let path = base & suffix
    if fileExists(path):
      dependsOn(path)
      var reader = nifreader.open(path)
      defer: nifreader.close(reader)
      let root = peekRootInfo(reader, declaration.pool)
      if root.filePath != "" and root.filePath != declaration.info.filePath: return root
      break
  result = declaration.info

proc localModule(c: var Bindings; n: NifCursor; owner: string; path = ""): Scope =
  for existing in c.imports:
    if existing.owner == owner: return existing
  let source = if path != "": n.info else: moduleSource(owner, n)
  let file = if path != "": path else: source.filename
  result = Scope(owner: owner, file: file, info: source)
  # The implicit self-module can see its own private declarations. Never
  # import self, and never identify a foreign module by its basename.
  if owner == c.client:
    result.module = if file.endsWith(".nim"): file[0 .. ^5] else: file
  else:
    result.module = alias(owner)
    var node = createTree()
    node.withTree FromimportS, source:
      node.withTree InfixX, source:
        node.addIdent "as"
        node.addStrLit file
        node.addIdent result.module
      node.withTree NilX, source: discard
    c.prelude.add snapshot(node)
  c.imports.add result

proc importOwnerSymbol(c: var Bindings; info: LineInfo; owner, file, name: string; symNode: NifCursor) =
  # `from "owner.nim" as ssModule import nil` does not populate symbols that
  # owner re-exported via `export othermod` in Nimony 0.6.5. Importing the
  # exact referenced name under the same alias resolves both direct and
  # re-exported owner symbols without requiring a wildcard client import.
  if owner == c.client: return
  let key = owner & ":" & name
  if key in c.symImports: return
  c.symImports.add key
  var node = createTree()
  node.withTree FromimportS, info:
    node.withTree InfixX, info:
      node.addIdent "as"
      node.addStrLit file
      node.addIdent alias(owner)
    node.addSubtree symNode
  c.prelude.add snapshot(node)

proc scope(c: var Bindings; opts: Options; role: string): Scope =
  # A substituted argument can carry the client's location.
  result = c.localModule(opts.ownerNode, opts.source)
  result.label = opts.label
  result.role = role

proc isName(n: NifCursor): bool = n.kind == Ident or n.exprKind == QuotedX

proc ungroup*(n: NifCursor): NifCursor =
  # Only in callee position. Keep tuples and argument syntax intact.
  result = n
  while result.exprKind == ParX: result = result.firstChild

proc isProvider*(n: NifCursor): bool =
  n.isName and not (n.kind == Ident and n.identText in ["true", "false", "nil"])

proc isNumericLiteral(n: NifCursor): bool =
  if n.kind in {IntLit, UIntLit, FloatLit}: return true
  if n.kind == TagLit and n.tagText == "suf":
    let v = n.firstChild
    return v.kind in {IntLit, UIntLit, FloatLit}
  result = false

proc isLiteral(n: NifCursor): bool =
  if n.kind in {IntLit, UIntLit, FloatLit, CharLit, StrLit}: return true
  if n.kind == Ident and n.identText in ["true", "false", "nil"]: return true
  if n.kind == TagLit and n.tagText in ["true", "false", "nil"]: return true
  if n.kind == TagLit and n.tagText == "suf": return isNumericLiteral(n)
  if n.kind == TagLit and n.tagText == "prefix":
    var op = n.firstChild
    if op.kind == Ident and op.identText in ["-", "+"]:
      skip op
      if op.hasMore and isNumericLiteral(op):
        skip op
        return not op.hasMore
  result = false

proc qualified(module: string; n: NifCursor): NifCursor =
  var q = createTree()
  q.withTree DotX, n.info:
    q.addIdent module
    q.addSubtree n
  snapshot(q)

proc protect*(c: var Bindings; tree: var NifBuilder; info: LineInfo) =
  tree.addAnchor(c.anchor, info)

proc verify(checks: var seq[NifCursor]; anchor: var string; candidate: NifCursor; owner, label: string;
    codecModule = "") =
  var check = createTree()
  check.withTree CallS, candidate.info:
    check.withTree CchoiceX, candidate.info:
      check.addAnchor(anchor, candidate.info)
      check.bindSym "ssCheckBinding"
    check.addStrLit owner
    check.addStrLit label
    check.addSubtree candidate
    if codecModule != "": check.addStrLit codecModule
    if candidate.exprKind == AtX: check.addSubtree candidate.firstChild
    if owner in [".", "enumDefault"]:
      check.addSubtree candidate.firstChild
      check.withTree CallS, candidate.info:
        check.bindSym "typeof"
        check.addSubtree candidate.firstChild
  checks.add snapshot(check)

proc verifyConst(checks: var seq[NifCursor]; anchor: var string; candidate: NifCursor) =
  var check = createTree()
  check.withTree CallS, candidate.info:
    check.withTree CchoiceX, candidate.info:
      check.addAnchor(anchor, candidate.info)
      check.bindSym "ssCheckConst"
    check.addSubtree candidate
  checks.add snapshot(check)

proc containsEnumMember(body: NifCursor; member: SymId): bool =
  result = false
  if body.typeKind notin {EnumT, OnumT}: return
  for item in body.children:
    if item.kind == TagLit and item.tagText == "efld" and item.firstChild.symId == member: return true

proc checkBinding*(input, defs: NifCursor): NifBuilder {.raises: SchemaError.} =
  var arg = callArgs(input)
  let owner = arg.stringValue
  skip arg
  let label = arg.stringValue
  skip arg
  case owner
  of "typeRef":
    let error = "unsupported " & label & "; expected a type"
    if arg.kind == Symbol:
      if not defs.firstChild.hasMore:
        var known = createTree()
        known.bindSym "Opt"
        return needTypes([arg.symId, snapshot(known).symId])
      if not findTypeDecl(defs, arg.symId).hasMore:
        bad(arg, error)
    elif arg.typeKind == NoType:
      bad(arg, error)
  of "defaultValue":
    let error = "unsupported defaultValue expression on " & label &
        "; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)"
    if arg.kind == Symbol:
      if not defs.firstChild.hasMore:
        var known = createTree()
        known.bindSym "Opt"
        return needTypes([arg.symId, snapshot(known).symId])
      if findTypeDecl(defs, arg.symId).hasMore:
        bad(arg, error)
  of "enumDefault":
    let error = "unsupported defaultValue expression on " & label &
        "; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)"
    if arg.exprKind in {DotX, DdotX, TupatX}:
      bad(arg, error)
    var receiver = arg
    skip receiver
    var typ = receiver
    skip typ
    var member = false
    if arg.kind == Symbol and receiver.kind == Symbol and typ.kind == Symbol:
      # Only type aliases may stand between an enum selector and its owner.
      var cursor = receiver
      var seen: seq[SymId] = @[]
      while cursor.kind == Symbol and cursor.symId notin seen:
        seen.add cursor.symId
        let decl = findDecl(defs, cursor.symId)
        if not decl.hasMore: return needTypes(cursor.symId)
        if decl.stmtKind != TypeS: break
        if cursor.symId == typ.symId:
          member = containsEnumMember(decl.asTypeDecl.body, arg.symId)
          break
        cursor = decl.asTypeDecl.body
    if not member: bad(arg, error)
  of ".":
    # A missing member can turn `Type.name` into a call to a client proc.
    if arg.exprKind notin {DotX, DdotX, TupatX}:
      var receiver = arg
      skip receiver
      var typ = receiver
      skip typ
      var member = false
      if arg.kind == Symbol and receiver.kind == Symbol and typ.kind == Symbol:
        var cursor = receiver
        var seen: seq[SymId] = @[]
        while cursor.kind == Symbol and cursor.symId notin seen:
          seen.add cursor.symId
          let decl = findDecl(defs, cursor.symId)
          if not decl.hasMore: return needTypes(cursor.symId)
          if decl.stmtKind != TypeS: break
          if cursor.symId == typ.symId:
            member = containsEnumMember(decl.asTypeDecl.body, arg.symId)
            break
          cursor = decl.asTypeDecl.body
      if not member: bad(arg, "expected a member in " & label & "; extract a model-local function")
  of "[]":
    # `at` also denotes indexing. A specialization yields a symbol or
    # structural type, never a call to a client-defined `[]`.
    let app = arg
    skip arg
    if app.kind == Symbol or app.typeKind != NoType: discard
    elif app.exprKind == ErrX and arg.exprKind in {OchoiceX, CchoiceX}: discard
    else: bad(app, "expected a generic specialization in " & label & "; extract a model-local function for indexing")
  else: bad(input, "invalid binding check")
  result = createTree()
  result.withTree StmtsS, input.info: discard

proc qualifier(n: NifCursor; s: Scope; callable: bool): string =
  # These namespaces have a known identity before the owner's exports
  # have been queried. Other roots may also denote enum types.
  if n.exprKind == DotX and n.firstChild.kind == Ident:
    let name = n.firstChild.identText
    if name == "system": return systemModule()
    if name == "opt": return optModule()
    # The model's short name is allowed on named hooks and qualified owner refs.
    if callable and name & ".nim" == s.file: return s.owner
  result = ""

proc unsupported(n: NifCursor; s: Scope): NifCursor =
  let hint =
    if s.role == "defaultValue":
      "; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)"
    elif s.role == "defaultWith":
      "; pass a named zero-argument factory (extract a function if needed)"
    else:
      "; use a named model-local provider (extract a function if needed)"
  var err = errorTree("sersir: unsupported " & s.role & " expression on " & s.label & hint, n.info)
  snapshot(err)

# First pass: put a reference in the skeleton and a qualified lookup in a
# template. Ordinary typed arguments cannot carry a lone template or magic
# ("must be called"). An untyped argument defers the call but not lookup.
proc request(c: var Bindings; module: string; n: NifCursor; checkValue = false): QueryId =
  result = c.queries.nextId
  let query = if module == "": n else: qualified(module, n)
  if checkValue: c.addresses.add query
  c.queries.add query

proc reference(c: var Bindings; s: Scope; n: NifCursor; owner = ""; callable = false): NifCursor =
  var refNode = createTree()
  refNode.openTree("ssRef", n.info)
  let name = if n.kind == Ident: n.identText else: renderNode(n.firstChild)
  refNode.addSubtree n
  let message = s.role & "(" & name & ")"
  refNode.addStrLit message & " on " & s.label
  let looseType = s.role in ["with", "via"] and not callable
  # A reference carries the diagnostic and one or more lookup groups.
  # Within a group, try the next spelling only if the previous one failed.
  for id in [s.owner, systemModule(), optModule()]:
    if owner != "" and id != owner: continue
    let module = if id == s.owner: s.module elif id == systemModule(): "system" else: alias(id)
    let tag = if looseType and id == s.owner: "*" & id else: id
    if looseType and id == s.owner and s.module == alias(s.owner):
      c.importOwnerSymbol(s.info, s.owner, s.file, name, n)
    refNode.addStrLit tag
    refNode.addStrLit module
    refNode.addIntLit int(c.request(module, n, callable and module == alias(s.owner)))
    # The self-module may be shadowed (e.g. const settings in settings.nim).
    if id == s.owner and s.module != alias(s.owner):
      refNode.addIntLit int(c.request("", n, true))
  refNode.closeTree()
  snapshot(refNode)

proc resolvedStructure(n: NifCursor): bool =
  # A semantic tuple may still carry literal labels. Never treat a free
  # identifier inside a raw type expression as a resolved argument.
  if n.kind == Ident: return false
  if n.kind == TagLit:
    var label = n.tagText == "kv"
    for child in n.children:
      if not (label and child.kind == Ident) and not resolvedStructure(child): return false
      label = false
  result = true

proc typeArg(c: var Bindings; node: NifCursor; s: Scope): NifCursor =
  ## Bind a type or static generic argument (used by `wireType` and `hook[...]`).
  ## Keeps the grammar closed: literals, named types/constants, module-qualified
  ## names, generic applications, and tuple/array type forms.
  let n = node
  if n.isProvider:
    return c.reference(s, n)
  if n.isLiteral:
    if n.kind == TagLit and n.tagText == "prefix":
      var op = n.firstChild
      var val = op
      skip val
      var call = createTree()
      call.withTree CallS, n.info:
        call.addSubtree c.reference(s, op, systemModule(), callable = true)
        call.addSubtree val
      return snapshot(call)
    return n
  if n.kind != TagLit or n.typeKind in {IT, UT, FT, CT, BoolT} or
      (n.typeKind in {TupleT, ArrayT} and resolvedStructure(n)):
    return n
  var tree = createTree()
  if n.exprKind == DotX:
    let dot = n.asDot
    if not dot.field.isName or not dot.obj.isProvider: return unsupported(n, s)
    let owner = qualifier(n, s, true)
    let reexport = owner == "" and s.role in ["with", "via"] and s.owner != c.client and dot.obj.kind == Ident
    if owner != "" or reexport:
      let obj = if s.module == alias(s.owner): qualified(s.module, dot.obj) else: dot.obj
      tree.openTree("ssDot", n.info)
      tree.addIntLit int(c.receivers.nextId)
      c.receivers.add obj
      tree.addStrLit s.owner
      tree.addStrLit s.role & " on " & s.label
      if reexport:
        # A.B can also be an enum argument. Probe A and B through the
        # declaring module, even when the client imported only the model.
        c.importOwnerSymbol(s.info, s.owner, s.file, dot.obj.identText, dot.obj)
        tree.addStrLit dot.obj.identText
      tree.addSubtree c.reference(s, dot.field, if reexport: s.owner else: owner)
      tree.addSubtree dot.field
      tree.closeTree()
      return snapshot(tree)
    if s.role in ["with", "via"] and s.owner == c.client:
      var refNode = createTree()
      refNode.openTree("ssRef", n.info)
      refNode.addSubtree n
      refNode.addStrLit s.role & "(" & renderNode(n) & ") on " & s.label
      refNode.addStrLit "*" & s.owner
      refNode.addStrLit ""
      refNode.addIntLit int(c.request("", n))
      refNode.closeTree()
      return snapshot(refNode)
    tree.withTree DotX, n.info:
      tree.addSubtree c.reference(s, dot.obj, s.owner)
      tree.addSubtree dot.field
    result = snapshot(tree)
    c.checks.verify(c.anchor, result, ".", s.role & " on " & s.label)
  elif n.exprKind == AtX:
    let head = n.firstChild.ungroup
    if not head.isName and qualifier(head, s, true) == "" and
        not (s.role in ["with", "via"] and head.exprKind == DotX):
      return unsupported(n, s)
    tree.openTree(n.tagId, n.info)
    var first = true
    for child in n.children:
      if first:
        if head.isName: tree.addSubtree c.reference(s, head)
        else: tree.addSubtree c.typeArg(head, s)
      else:
        tree.addSubtree c.typeArg(child, s)
      first = false
    tree.closeTree()
    result = snapshot(tree)
    c.checks.verify(c.anchor, result, "[]", s.role & " on " & s.label)
  elif n.tagText in ["par", "tup", "kv"]:
    if n.tagText == "kv" and not n.firstChild.isName:
      return unsupported(n, s)
    tree.openTree(n.tagId, n.info)
    var first = true
    for child in n.children:
      if first and n.tagText == "kv": tree.addSubtree child
      else: tree.addSubtree c.typeArg(child, s)
      first = false
    tree.closeTree()
    result = snapshot(tree)
  else:
    result = unsupported(n, s)

proc bindBody*(dest: var NifBuilder; c: Bindings; body: NifCursor) =
  var anchor = c.anchor
  if c.queries.len > 0: ensureAnchor(anchor)
  dest.withTree StmtsS, body.info:
    dest.declareAnchor(anchor, body.info)
    for node in c.prelude: dest.addSubtree node
    if c.queries.len == 0:
      for check in c.checks: dest.addSubtree check
      dest.addSubtree body
    else:
      dest.withTree CallS, body.info:
        dest.withTree CchoiceX, body.info:
          dest.addSymUse anchor, body.info
          dest.bindSym "ssBindExpr"
        dest.addStrLit c.client
        # Nimony also probes untyped arguments during overload resolution.
        # Keep the incomplete body dormant until all references are bound.
        dest.withTree WhenS, body.info:
          dest.withTree ElifU, body.info:
            dest.withTree FalseX, body.info: discard
            dest.withTree StmtsS, body.info:
              for op in c.opImports:
                dest.openTree("ssOwnerOp", op.info)
                dest.addStrLit op.file
                dest.addStrLit op.op
                dest.addIntLit int(op.query)
                dest.closeTree()
              for check in c.checks: dest.addSubtree check
              dest.addSubtree body
        dest.withTree StmtsS, body.info:
          dest.withTree TemplateS, body.info:
            dest.addSymDef genSym(), body.info
            dest.addEmptyNode3()
            let arg = genSym()
            dest.withTree ParamsU, body.info:
              dest.withTree ParamU, body.info:
                dest.addSymDef arg, body.info
                dest.addEmptyNode2()
                dest.withTree UntypedT, body.info: discard
                dest.addEmptyNode()
            dest.addEmptyNode3()
            dest.withTree StmtsS, body.info:
              for q in c.queries:
                dest.withTree CallS, q.info:
                  dest.addSubtree q
                  dest.addSymUse arg, q.info
              # `needTypes` cannot distinguish a proc variable from a routine.
              # Ask sem for addressable model values in the same dormant body.
              for q in c.addresses:
                dest.withTree DiscardS, q.info:
                  dest.withTree CallS, q.info:
                    dest.bindSym "addr"
                    dest.addSubtree q
        for r in c.receivers:
          dest.withTree CallS, r.info:
            dest.bindSym "typeof"
            dest.addSubtree r
          dest.addSubtree r

type Answers = object
  names, shared: Pool[QueryId, NifCursor]
  types, receivers: Pool[ReceiverId, NifCursor]
  declarations: NifCursor
  requested, values: seq[SymId]
  checked: Pool[ReceiverId, bool]
  anchor, client: string
  checks: seq[NifCursor]

type Candidates = object
  syms: seq[NifCursor]
  key: QueryId
  module: string

proc candidates(a: Answers; n: NifCursor; call: bool; allExports = false): Candidates =
  result = Candidates()
  var arg = n.firstChild
  skip arg
  skip arg
  var first = true
  # Filter by semantic module ID, even on the self-lookup fallback.
  # Local callables shadow imported overloads.
  while arg.hasMore:
    let rawOwner = arg.stringValue
    let allowImported = rawOwner.startsWith("*")
    let owner = if allowImported: rawOwner[1 .. ^1] else: rawOwner
    skip arg
    var module = arg.stringValue
    skip arg
    # Each source reference has its own queries, even for identical names.
    if first: result.key = QueryId(arg.intValue)
    let start = result.syms.len
    var fallback: seq[NifCursor] = @[]
    while arg.hasMore and arg.kind == IntLit:
      let head = a.names[QueryId(arg.intValue)]
      skip arg
      if result.syms.len != start: continue
      if head.exprKind in {OchoiceX, CchoiceX}:
        for sym in head.children:
          if sym.kind == Symbol:
            if moduleId(sym.symText) == owner: result.syms.add sym
            elif allowImported: fallback.add sym
      elif head.kind == Symbol:
        if moduleId(head.symText) == owner: result.syms.add head
        elif allowImported: fallback.add head
      if result.syms.len > start and start == 0: result.module = module
      module = ""
    if (allExports or result.syms.len == start) and fallback.len > 0:
      for sym in fallback: result.syms.add sym
    if result.syms.len > 0 and (not call or first): break
    first = false

proc choice(a: var Answers; n: NifCursor; syms: seq[NifCursor]; closed: bool): NifCursor =
  if syms.len == 0:
    var label = n.firstChild
    skip label
    var err = errorTree("sersir: cannot resolve " & label.stringValue &
        "; export the handler from the model module", n.info)
    return snapshot(err)
  if syms.len == 1 and not closed: return syms[0]
  var tree = createTree()
  tree.withTree CchoiceX, n.info:
    if closed: tree.addAnchor(a.anchor, n.info)
    for sym in syms: tree.addSubtree sym
  snapshot(tree)

proc reexportedType(a: var Answers; refNode: NifCursor; module, label: string): NifCursor =
  # Nimony does not retain the imported namespace on a re-export. Only
  # narrow the exact owner's exports by filename. Never query the client.
  let found = a.candidates(refNode, false, allExports = true)
  if found.syms.len > 0 and not a.declarations.firstChild.hasMore:
    for sym in found.syms:
      if sym.symId notin a.requested: a.requested.add sym.symId
    return refNode
  var matches: seq[NifCursor] = @[]
  for sym in found.syms:
    let decl = findTypeDecl(a.declarations, sym.symId)
    if decl.hasMore and decl.asTypeDecl.name.info.filename == module & ".nim":
      matches.add sym
  if matches.len == 1: return matches[0]
  var err = errorTree("sersir: cannot resolve " & module & "." & renderNode(refNode.firstChild) &
      " in " & label & "; export the type from the model module", refNode.info)
  snapshot(err)

proc dot(a: var Answers; n: NifCursor): NifCursor =
  var arg = n.firstChild
  let index = ReceiverId(arg.intValue)
  let receiver = a.receivers[index]
  let typ = a.types[index]
  skip arg
  let owner = arg.stringValue
  skip arg
  let label = arg.stringValue
  skip arg
  let qualifier = if arg.kind == StrLit: arg.stringValue else: ""
  if qualifier != "": skip arg
  if receiver.exprKind == ErrX or (typ.kind == TagLit and typ.tagText == "module"):
    if qualifier != "": return a.reexportedType(arg, qualifier, label)
    return arg
  if receiver.kind != Symbol or (qualifier == "" and moduleId(receiver.symText) != owner):
    var err = errorTree("sersir: unsupported selector in " & label, n.info)
    return snapshot(err)
  skip arg
  var field = createTree()
  field.withTree DotX, n.info:
    field.addSubtree receiver
    field.addSubtree arg
  result = snapshot(field)
  if not a.checked[index]:
    a.checked[index] = true
    let mode = if label.startsWith("defaultValue on "): "enumDefault" else: "."
    a.checks.verify(a.anchor, result, mode, label)

proc replace(dest: var NifBuilder; a: var Answers; n: NifCursor; call = false)

proc arguments(a: var Answers; node: NifCursor): NifCursor =
  var arg = node.firstChild
  skip arg
  var tree = createTree()
  tree.withTree StmtsS, node.info:
    while arg.hasMore:
      tree.replace(a, arg)
      skip arg
  snapshot(tree)

type BoundCall = object
  info: LineInfo
  params, types: NifCursor

proc emit(dest: var NifBuilder; call: BoundCall; head: NifCursor) =
  dest.withTree CallS, call.info:
    if call.types.hasMore:
      dest.withTree AtX, call.types.info:
        dest.addSubtree head
        for typ in call.types.children: dest.addSubtree typ
    else: dest.addSubtree head
    for param in call.params.children: dest.addSubtree param

proc valueHead(found: Candidates; name: NifCursor): NifCursor {.requires: found.syms.len > 0.} =
  # A proc variable shadows imported routines. Keeping it inside a choice
  # crashes derefs. On self fallback use a computed callee so the argument
  # type cannot introduce a different routine.
  if found.module != "": return qualified(found.module, name.firstChild)
  var value = createTree()
  value.withTree DerefX, name.info:
    value.withTree AddrX, name.info: value.addSubtree found.syms[0]
  snapshot(value)

proc bindArgs(a: var Answers; n: NifCursor): BoundCall =
  result = BoundCall(info: n.info, params: a.arguments(n))
  if n.firstChild.exprKind == AtX: result.types = a.arguments(n.firstChild)

proc bindCall(dest: var NifBuilder; a: var Answers; n, head: NifCursor) =
  let name = if head.tagText == "ssDot": a.dot(head) else: head
  if name.kind != TagLit or name.tagText != "ssRef":
    dest.emit(a.bindArgs(n), name)
    return
  let found = a.candidates(name, true)
  let call = a.bindArgs(n)
  var labelCursor = name.firstChild
  skip labelCursor
  let label = if labelCursor.kind == StrLit: labelCursor.stringValue else: ""
  let isDefaultWith = label.startsWith("defaultWith(")
  if found.syms.len > 0:
    let id = found.syms[0].symId
    if isDefaultWith:
      # Reject type constructors such as `defaultWith(Point)` or `defaultWith(Box[int])`.
      if not a.declarations.firstChild.hasMore:
        if id notin a.requested: a.requested.add id
        return
      if findTypeDecl(a.declarations, id).hasMore:
        var err = errorTree("sersir: unsupported defaultWith expression (" & label &
            "); pass a named zero-argument factory, not a type constructor (extract a function if needed)", name.info)
        dest.addSubtree snapshot(err)
        return
    if not call.types.hasMore:
      if found.syms.len == 1 and found.module != "":
        dest.emit(call, qualified(found.module, name.firstChild))
        return
      if id in a.values:
        dest.emit(call, found.valueHead(name))
        return
    if not a.declarations.firstChild.hasMore:
      if id notin a.requested: a.requested.add id
      return # This pass only collects requests; arguments have been visited.
    if findTypeDecl(a.declarations, id).hasMore:
      dest.emit(call, found.syms[0])
      return
  dest.emit(call, a.choice(name, found.syms, true))

proc replace(dest: var NifBuilder; a: var Answers; n: NifCursor; call = false) =
  if n.kind != TagLit:
    dest.addSubtree n
    return
  if n.tagText == "call":
    var head = n.firstChild
    if head.exprKind == AtX: head = head.firstChild
    if head.kind == TagLit and head.tagText in ["ssRef", "ssDot"]:
      dest.bindCall(a, n, head)
      return
    if head.kind == TagLit and head.tagText == "ssWithOp":
      # Prefer owner's serialize/deserialize when the codec tag belongs to the model owner,
      # so client generic catch-alls cannot hijack an owner-declared codec.
      var hArg = head.firstChild
      let opName = hArg.stringValue
      skip hArg
      let owner = hArg.stringValue
      skip hArg
      let qid = QueryId(hArg.intValue)
      let call = a.bindArgs(n)
      var codecNode = default(NifCursor)
      for p in call.params.children: codecNode = p
      var codecSym = codecNode
      while codecSym.exprKind == AtX: codecSym = codecSym.firstChild
      var ownerOwned = false
      if codecSym.kind == Symbol:
        var cur = codecSym
        var seenAlias: seq[SymId] = @[]
        while cur.kind == Symbol and cur.symId notin seenAlias:
          seenAlias.add cur.symId
          if moduleId(cur.symText) == owner:
            ownerOwned = true
            break
          if not a.declarations.firstChild.hasMore:
            if cur.symId notin a.requested: a.requested.add cur.symId
            return
          let declNode = findTypeDecl(a.declarations, cur.symId)
          if not declNode.hasMore:
            if cur.symId notin a.requested: a.requested.add cur.symId
            return
          let td = declNode.asTypeDecl
          if td.sourceModule == owner:
            ownerOwned = true
            break
          if td.body.kind == Symbol:
            cur = td.body
          else:
            break
      var syms: seq[NifCursor] = @[]
      if ownerOwned:
        let found = a.names[qid]
        if found.exprKind in {OchoiceX, CchoiceX}:
          for s in found.children:
            if s.kind == Symbol and moduleId(s.symText) == owner: syms.add s
        elif found.kind == Symbol and moduleId(found.symText) == owner: syms.add found
      if syms.len > 0:
        var choice = createTree()
        choice.withTree CchoiceX, head.info:
          choice.addAnchor(a.anchor, head.info)
          for s in syms: choice.addSubtree s
        dest.emit(call, snapshot(choice))
      else:
        var ident = createTree()
        ident.addIdent opName
        dest.emit(call, snapshot(ident))
      return
  if n.tagText == "ssOwnerOp":
    var arg = n.firstChild
    let file = arg.stringValue
    skip arg
    let op = arg.stringValue
    skip arg
    let head = a.names[QueryId(arg.intValue)]
    var found = head.kind == Symbol
    if not found and head.exprKind in {OchoiceX, CchoiceX}:
      for sym in head.children:
        if sym.kind == Symbol:
          found = true
          break
    if found:
      dest.withTree FromimportS, n.info:
        dest.addStrLit file
        dest.addIdent op
    else:
      dest.withTree StmtsS, n.info: discard
    return
  if n.tagText == "ssDot":
    let value = a.dot(n)
    dest.replace(a, value, call)
  elif n.tagText == "ssRef":
    let found = a.candidates(n, call)
    dest.addSubtree a.choice(n, found.syms, call)
  else:
    dest.openTree(n.tagId, n.info)
    var first = true
    for child in n.children:
      dest.replace(a, child, first and (n.tagText == "call" or (call and n.exprKind == AtX)))
      first = false
    dest.closeTree()

proc resolveExpr*(input, defs: NifCursor): NifBuilder =
  var args = callArgs(input)
  var a = Answers(client: args.stringValue, declarations: defs)
  skip args
  var body = args.firstChild.firstChild
  skip body
  skip args
  let lookup = args.firstChild.asRoutine
  let param = lookup.params.firstChild.asLocal.name.symId
  for item in lookup.body.children:
    if item.stmtKind == DiscardS:
      let address = item.firstChild
      if address.exprKind == AddrX and address.firstChild.kind == Symbol:
        a.values.add address.firstChild.symId
    else:
      var head = item
      if item.stmtKind == CallS:
        # A shadowed module turns m.f(arg) into f(m, arg). Only accept
        # the original query shape; otherwise try the self-lookup fallback.
        var arg = item.firstChild
        skip arg
        if arg.hasMore and arg.kind == Symbol and arg.symId == param:
          skip arg
          if not arg.hasMore: head = item.firstChild
      a.names.add head
      a.shared.add default(NifCursor)
  skip args
  while args.hasMore:
    a.types.add args
    skip args
    a.receivers.add args
    skip args
    a.checked.add false
  var resolved = createTree()
  resolved.replace(a, body)
  if a.requested.len > 0:
    # needTypes omits routines. Include a known type so even an all-routine
    # batch has a distinguishable second round.
    var known = createTree()
    known.bindSym "Opt"
    a.requested.add snapshot(known).symId
    return needTypes(a.requested)
  result = createTree()
  result.withTree StmtsS, input.info:
    result.declareAnchor(a.anchor, input.info)
    for check in a.checks: result.addSubtree check
    result.addSubtree snapshot(resolved)

proc hook*(c: var Bindings; node: NifCursor; opts: Options; role: string): NifCursor =
  let n = node.ungroup
  let s = c.scope(opts, role)
  let head = if n.exprKind == AtX: n.firstChild.ungroup else: n
  if head.isName: result = c.reference(s, head, s.owner, callable = true)
  elif qualifier(head, s, true) == s.owner:
    var name = head.firstChild
    skip name
    if not name.isName: return unsupported(n, s)
    result = c.reference(s, name, s.owner, callable = true)
  else: return unsupported(n, s)
  if n.exprKind == AtX:
    discard c.localModule(n, optModule(), "std/opt")
    var app = createTree()
    app.openTree(n.tagId, n.info)
    app.addSubtree result
    var arg = n.firstChild
    skip arg
    while arg.hasMore:
      app.addSubtree c.typeArg(arg, s)
      skip arg
    app.closeTree()
    result = snapshot(app)
    c.checks.verify(c.anchor, result, "[]", role & " on " & s.label)

proc typeRef*(c: var Bindings; node: NifCursor; opts: Options; role: string): NifCursor =
  let n = node.ungroup
  if n.kind == Symbol:
    c.checks.verify(c.anchor, n, "typeRef", role & " on " & opts.label)
    return n
  let s = c.scope(opts, role)
  if n.isLiteral: return unsupported(n, s)
  discard c.localModule(n, optModule(), "std/opt")
  result = c.typeArg(n, s)
  c.checks.verify(c.anchor, result, "typeRef", role & " on " & opts.label)

proc ownerImport*(c: var Bindings; _: NifCursor; opts: Options; opName: string) =
  if opts.source == c.client: return
  for existing in c.opImports:
    if existing.owner == opts.source and existing.op == opName: return
  let s = c.scope(opts, opName)
  var ident = createTree()
  ident.addIdent opName
  let opNode = snapshot(ident)
  c.importOwnerSymbol(s.info, s.owner, s.file, opName, opNode)
  let q = c.request(s.module, opNode)
  c.opImports.add (owner: s.owner, file: s.file, op: opName, info: s.info, query: q)

proc withOp*(c: var Bindings; node: NifCursor; opts: Options; opName: string): NifCursor =
  if opts.source == c.client:
    var ident = createTree()
    ident.addIdent opName
    return snapshot(ident)
  c.ownerImport(node, opts, opName)
  var q = QueryId(0)
  for existing in c.opImports:
    if existing.owner == opts.source and existing.op == opName:
      q = existing.query
      break
  var tree = createTree()
  tree.openTree("ssWithOp", node.info)
  tree.addStrLit opName
  tree.addStrLit opts.source
  tree.addIntLit int(q)
  tree.closeTree()
  snapshot(tree)

proc defaultExpr*(c: var Bindings; n: NifCursor; opts: Options): NifCursor =
  ## Allowed defaultValue forms include literals, named constants, or simple
  ## enum members of a compatible type. Everything else must use `defaultWith`.
  let s = c.scope(opts, "defaultValue")
  if n.isLiteral:
    if n.kind == TagLit and n.tagText == "prefix":
      var op = n.firstChild
      var val = op
      skip val
      var call = createTree()
      call.withTree CallS, n.info:
        call.addSubtree c.reference(s, op, systemModule(), callable = true)
        call.addSubtree val
      return snapshot(call)
    return n
  if n.kind == Symbol:
    c.checks.verify(c.anchor, n, "defaultValue", s.label)
    c.checks.verifyConst(c.anchor, n)
    return n
  if n.isProvider:
    result = c.reference(s, n, s.owner)
    c.checks.verify(c.anchor, result, "defaultValue", s.label)
    c.checks.verifyConst(c.anchor, result)
    return
  if n.exprKind == DotX:
    let dot = n.asDot
    if not dot.field.isName: return unsupported(n, s)
    if qualifier(n, s, true) == s.owner:
      let obj = if s.module == alias(s.owner): qualified(s.module, dot.obj) else: dot.obj
      var tree = createTree()
      tree.openTree("ssDot", n.info)
      tree.addIntLit int(c.receivers.nextId)
      c.receivers.add obj
      tree.addStrLit s.owner
      tree.addStrLit s.role & " on " & s.label
      tree.addSubtree c.reference(s, dot.field, s.owner)
      tree.addSubtree dot.field
      tree.closeTree()
      result = snapshot(tree)
      c.checks.verify(c.anchor, result, "defaultValue", s.label)
      c.checks.verifyConst(c.anchor, result)
      return
    if dot.obj.exprKind == DotX and qualifier(dot.obj, s, true) == s.owner:
      let inner = dot.obj.asDot
      if not inner.field.isName: return unsupported(n, s)
      var tree = createTree()
      tree.withTree DotX, n.info:
        tree.addSubtree c.reference(s, inner.field, s.owner)
        tree.addSubtree dot.field
      result = snapshot(tree)
      c.checks.verify(c.anchor, result, "enumDefault", s.label)
      return
    if dot.obj.isProvider:
      var tree = createTree()
      tree.withTree DotX, n.info:
        tree.addSubtree c.reference(s, dot.obj, s.owner)
        tree.addSubtree dot.field
      result = snapshot(tree)
      c.checks.verify(c.anchor, result, "enumDefault", s.label)
      return
  result = unsupported(n, s)

proc implicitDefault*(c: var Bindings; f: Field): NifCursor =
  let s = c.scope(f.opts, "default(T)")
  var ident = createTree()
  ident.addIdent "default"
  var call = createTree()
  call.withTree CallS, f.decl.name.info:
    call.addSubtree c.reference(s, snapshot(ident), systemModule(), callable = true)
    call.addSubtree f.decl.typ
  snapshot(call)
