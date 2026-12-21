## Pragma arguments are syntax, not typed expressions. Keep a closed grammar
## here. Only sem chooses overloads and types; never look up a free name in
## the client or pass an unrecognized subtree through unchanged.
import plugins, schema, markers
import std/strutils
from std/opt import Opt

type
  Bindings* = object
    client*: string
    imports: seq[string]
    checks*: seq[NifCursor]
  Scope = object
    module, owner, label, role: string

proc optModule(): string =
  var marker = createTree()
  marker.bindSym "Opt"
  moduleId(snapshot(marker).symText)

proc systemModule(): string =
  var marker = createTree()
  marker.bindSym "int"
  moduleId(snapshot(marker).symText)

func alias(owner: string): string = "ssModule" & owner

proc filename(n: NifCursor): string =
  let path = n.info.filePath
  path[path.rfind('/') + 1 .. ^1]

proc localModule(c: var Bindings; n: NifCursor; owner, file: string): string =
  # The implicit self-module can see its own private declarations. Never
  # import self, and never identify a foreign module by its basename.
  if owner == c.client: return file[0 .. ^5]
  result = alias(owner)
  if owner notin c.imports:
    c.imports.add owner
    var node = createTree()
    node.withTree FromimportS, n.info:
      node.withTree InfixX, n.info:
        node.addIdent "as"
        node.addStrLit file
        node.addIdent result
      node.withTree NilX, n.info: discard
    c.checks.add snapshot(node)

proc scope(c: var Bindings; n: NifCursor; opts: Options; role: string): Scope =
  # The import is relative to the pragma's file, not to the client or plugin.
  Scope(module: c.localModule(n, opts.source, n.filename), owner: opts.source, label: opts.label, role: role)

proc isName(n: NifCursor): bool = n.kind == Ident or n.exprKind == QuotedX

proc isProvider*(n: NifCursor): bool =
  n.isName and not (n.kind == Ident and n.identText in ["true", "false", "nil"])

proc qualified(module: string; n: NifCursor): NifCursor =
  var q = createTree()
  q.withTree DotX, n.info:
    q.addIdent module
    q.addSubtree n
  snapshot(q)

proc verify(c: var Bindings; candidate: NifCursor; owner, label: string) =
  var check = createTree()
  check.withTree CallS, candidate.info:
    check.bindSym "ssCheckBinding"
    check.addStrLit owner
    check.addStrLit label
    check.addSubtree candidate
    if candidate.exprKind == AtX: check.addSubtree candidate.firstChild
  c.checks.add snapshot(check)

proc checkBinding*(input: NifCursor): NifBuilder {.raises: SchemaError.} =
  var arg = callArgs(input)
  let owner = arg.stringValue
  skip arg
  let label = arg.stringValue
  skip arg
  template check(sym: NifCursor) =
    if sym.kind != Symbol or moduleId(sym.symText) != owner:
      bad(arg, "cannot resolve " & label & "; export the handler from the model module")
  case owner
  of ".":
    # A missing field can turn `obj.name` into a call to a client proc.
    if arg.exprKind != DotX: bad(arg, "expected a field in " & label & "; use a model-local factory")
  of "[]":
    # `at` also denotes indexing. A specialization yields a symbol or
    # structural type, never a call to a client-defined `[]`. An overload
    # set (e.g. newSeq[int]) is ambiguous without the actual call arguments.
    let app = arg
    skip arg
    if app.kind == Symbol or app.typeKind != NoType: discard
    elif app.exprKind == ErrX and arg.exprKind in {OchoiceX, CchoiceX}: discard
    else: bad(app, "expected a generic specialization in " & label & "; use a model-local provider for indexing")
  else:
    if arg.exprKind in {OchoiceX, CchoiceX}:
      for sym in arg.children: check(sym)
    else: check(arg)
  result = createTree()
  result.withTree StmtsS, input.info: discard

proc checkedName(c: var Bindings; s: Scope; n: NifCursor; owner: string): NifCursor =
  let module = if owner == s.owner: s.module elif owner == systemModule(): "system" else: alias(owner)
  result = qualified(module, n)
  let name = if n.kind == Ident: n.identText else: renderNode(n.firstChild)
  c.verify(result, owner, s.role & "(" & name & ") on " & s.label)

proc qualifier(n: NifCursor; s: Scope): string =
  # Only these namespaces have an identity we can establish independently
  # of the client's imports. Other dot roots must denote a value.
  if n.exprKind == DotX and n.firstChild.kind == Ident:
    let name = n.firstChild.identText
    if name == "system": return systemModule()
    if name == "opt": return optModule()
    if name & ".nim" == n.filename: return s.owner
  result = ""

proc unsupported(n: NifCursor; s: Scope): NifCursor =
  var err = errorTree("sersir: unsupported " & s.role & " expression on " & s.label &
      "; use a named model-local provider", n.info)
  snapshot(err)

proc walk(dest: var NifBuilder; c: var Bindings; n: NifCursor; s: Scope; flags: var NifCursor; probe: bool) =
  # First collect declared() queries, then consume sem's answers in the same
  # order. A whole call must reach overload resolution, not a proc value.
  if n.isProvider:
    if probe:
      for module in [s.module, "system", alias(optModule())]:
        dest.withTree CallS, n.info:
          dest.bindSym "declared"
          dest.addSubtree qualified(module, n)
    else:
      let local = flags.exprKind == TrueX
      skip flags
      let builtin = flags.exprKind == TrueX
      skip flags
      let optional = flags.exprKind == TrueX
      skip flags
      let owner = if local or not (builtin or optional): s.owner elif builtin: systemModule() else: optModule()
      dest.addSubtree c.checkedName(s, n, owner)
  elif n.kind != TagLit or n.typeKind in {IT, UT, FT, CT, BoolT}:
    if not probe: dest.addSubtree n
  elif n.exprKind == DotX:
    var member = n.firstChild
    skip member
    let owner = qualifier(n, s)
    if not member.isName:
      if not probe: dest.addSubtree unsupported(n, s)
    elif owner != "":
      if not probe: dest.addSubtree c.checkedName(s, member, owner)
    elif probe: dest.walk(c, n.firstChild, s, flags, true)
    else:
      var field = createTree()
      field.withTree DotX, n.info:
        field.walk(c, n.firstChild, s, flags, false)
        field.addSubtree member
      let value = snapshot(field)
      c.verify(value, ".", s.role & " on " & s.label)
      dest.addSubtree value
  elif (n.exprKind == AtX and not n.firstChild.isName and qualifier(n.firstChild, s) == "") or
      (n.tagText == "kv" and not n.firstChild.isName):
    if not probe: dest.addSubtree unsupported(n, s)
  elif n.exprKind == AtX and not probe:
    var app = createTree()
    app.openTree(n.tagId, n.info)
    for child in n.children: app.walk(c, child, s, flags, false)
    app.closeTree()
    let value = snapshot(app)
    c.verify(value, "[]", s.role & " on " & s.label)
    dest.addSubtree value
  elif n.tagText in ["at", "call", "infix", "prefix", "par", "oconstr", "kv", "bracket", "tuple", "suf",
                     "true", "false", "nil"]:
    if not probe:
      if n.tagText in ["infix", "prefix"]: dest.openTree("call", n.info)
      else: dest.openTree(n.tagId, n.info)
    var first = true
    for child in n.children:
      if first and n.tagText == "kv":
        if not probe: dest.addSubtree child
      else: dest.walk(c, child, s, flags, probe)
      first = false
    if not probe: dest.closeTree()
  elif not probe: dest.addSubtree unsupported(n, s)

proc expression(c: var Bindings; n: NifCursor; s: Scope): NifCursor =
  if n.kind != TagLit and not n.isProvider: return n
  discard c.localModule(n, optModule(), "std/opt")
  var call = createTree()
  call.withTree CallS, n.info:
    call.bindSym "ssBindExpr"
    call.addStrLit s.module
    call.addStrLit s.owner
    call.addStrLit s.label
    call.addStrLit s.role
    call.addSubtree n
    var flags = default(NifCursor)
    call.walk(c, n, s, flags, true)
  result = snapshot(call)

proc resolveExpr*(input: NifCursor): NifBuilder =
  var args = callArgs(input)
  var s = default(Scope)
  s.module = args.stringValue
  skip args
  s.owner = args.stringValue
  skip args
  s.label = args.stringValue
  skip args
  s.role = args.stringValue
  skip args
  let value = args
  skip args
  var c = default(Bindings)
  var expr = createTree()
  expr.walk(c, value, s, args, false)
  result = createTree()
  result.withTree ExprX, value.info:
    result.withTree StmtsS, value.info:
      for check in c.checks: result.addSubtree check
    result.addSubtree snapshot(expr)

proc hook*(c: var Bindings; n: NifCursor; opts: Options; role: string): NifCursor =
  let s = c.scope(n, opts, role)
  var head = if n.exprKind == AtX: n.firstChild else: n
  if head.isName: result = c.checkedName(s, head, s.owner)
  elif qualifier(head, s) == s.owner:
    var name = head.firstChild
    skip name
    if not name.isName: return unsupported(n, s)
    result = c.checkedName(s, name, s.owner)
  else: return unsupported(n, s)
  if n.exprKind == AtX:
    var app = createTree()
    app.openTree(n.tagId, n.info)
    app.addSubtree result
    skip head
    while head.hasMore:
      app.addSubtree c.expression(head, s)
      skip head
    app.closeTree()
    result = snapshot(app)
    c.verify(result, "[]", role & " on " & s.label)

proc defaultExpr*(c: var Bindings; n: NifCursor; opts: Options): NifCursor =
  if n.isProvider: return c.hook(n, opts, "defaultValue")
  if n.kind != TagLit: return n
  c.expression(n, c.scope(n, opts, "defaultValue"))
