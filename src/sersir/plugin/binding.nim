## Custom pragma arguments arrive untyped. Qualify names in the declaring
## module and verify their semantic owner; leave overload selection to sem.
import plugins, schema, markers
import std/strutils
from std/opt import Opt

type Bindings* = object
  client*: string
  imports: seq[string]
  checks*: seq[NifCursor]

proc localModule(c: var Bindings; n: NifCursor; owner, file: string): string =
  # The implicit self-module can see its own private declarations. Never
  # import self, and never identify a foreign module by its basename.
  if owner == c.client: return file[0 .. ^5]
  result = "ssModule" & owner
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

proc ownerModule(c: var Bindings; n: NifCursor; owner: string): string =
  # Relative to the pragma's file, not to the client or the plugin.
  let path = n.info.filePath
  result = c.localModule(n, owner, path[path.rfind('/') + 1 .. ^1])

proc optModule(): string =
  var marker = createTree()
  marker.bindSym "Opt"
  result = moduleId(snapshot(marker).symText)

proc isName(n: NifCursor): bool = n.kind == Ident or n.exprKind == QuotedX

proc isProvider*(n: NifCursor): bool =
  n.isName and not (n.kind == Ident and n.identText in ["true", "false", "nil"])

proc qualified(module: string; n: NifCursor): NifCursor =
  var q = createTree()
  q.withTree DotX, n.info:
    q.addIdent module
    q.addSubtree n
  result = snapshot(q)

proc checkedName(c: var Bindings; module: string; n: NifCursor; opts: Options; role: string): NifCursor =
  result = qualified(module, n)
  let name = if n.kind == Ident: n.identText else: renderNode(n.firstChild)
  var check = createTree()
  check.withTree CallS, n.info:
    check.bindSym "ssCheckHook"
    check.addStrLit opts.source
    check.addStrLit role & "(" & name & ") on " & opts.label
    check.addSubtree result
  c.checks.add snapshot(check)

proc hook*(c: var Bindings; n: NifCursor; opts: Options; role: string): NifCursor =
  if n.isName:
    let module = c.ownerModule(n, opts.source)
    return c.checkedName(module, n, opts, role)
  if n.exprKind == DotX: return n
  var err = errorTree("sersir: expected a named " & role & " hook on " & opts.label, n.info)
  result = snapshot(err)

# A default expression is not a handler. Let sem decide which names the
# owner declares and which come from system or std/opt before checking
# the complete call. In particular, magic routines are not proc values.
proc mapDefault(dest: var NifBuilder; c: var Bindings; n: NifCursor; module: string;
                opts: Options; flags: var NifCursor; probe: bool) =
  # Walk the same name positions twice: emit declared() queries, then
  # consume their semantic answers in order. Never probe a field label.
  if n.isProvider:
    if probe:
      for scope in [module, "system", "ssModule" & optModule()]:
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
        let origin = optModule()
        dest.addSubtree c.checkedName("ssModule" & origin, n, Options(source: origin, label: opts.label), "defaultValue")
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

proc defaultExpr*(c: var Bindings; n: NifCursor; opts: Options): NifCursor =
  if n.isProvider:
    return c.hook(n, opts, "defaultValue")
  if n.kind != TagLit: return n
  let module = c.ownerModule(n, opts.source)
  discard c.localModule(n, optModule(), "std/opt")
  var call = createTree()
  call.withTree CallS, n.info:
    call.bindSym "ssDefaultExpr"
    call.addStrLit module
    call.addStrLit opts.source
    call.addStrLit opts.label
    call.addSubtree n
    var flags = default(NifCursor)
    call.mapDefault(c, n, module, opts, flags, true)
  result = snapshot(call)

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
  var c = default(Bindings)
  var expr = createTree()
  expr.mapDefault(c, value, module, Options(source: source, label: label), args, false)
  result = createTree()
  result.withTree ExprX, value.info:
    result.withTree StmtsS, value.info:
      for check in c.checks: result.addSubtree check
    result.addSubtree snapshot(expr)

proc checkHook*(input: NifCursor): NifBuilder {.raises: SchemaError.} =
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
