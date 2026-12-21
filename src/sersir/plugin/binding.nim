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

proc verify(c: var Bindings; candidate: NifCursor; owner, label: string; codecModule = "") =
  var check = createTree()
  check.withTree CallS, candidate.info:
    check.bindSym "ssCheckBinding"
    check.addStrLit owner
    check.addStrLit label
    check.addSubtree candidate
    if codecModule != "": check.addStrLit codecModule
    if candidate.exprKind == AtX: check.addSubtree candidate.firstChild
    if owner == ".":
      check.addSubtree candidate.firstChild
      check.withTree CallS, candidate.info:
        check.bindSym "typeof"
        check.addSubtree candidate.firstChild
  c.checks.add snapshot(check)

proc containsMember(body: NifCursor; member: SymId): bool =
  result = false
  # The compiler represents both `Enum.label` and `Sum.Branch` as an
  # enum-field symbol. Match it against the receiver's actual declaration.
  for item in body.children:
    if item.kind == TagLit and item.tagText == "efld" and item.firstChild.symId == member: return true
    if item.stmtKind == CaseS and item.firstChild.asLocal.name.symId.symBasename == "`kind":
      for arm in item.children:
        if arm.otherKind == OfU:
          for tag in arm.firstChild.children:
            if tag.kind == Symbol and tag.symId == member: return true

proc checkBinding*(input, defs: NifCursor): NifBuilder {.raises: SchemaError.} =
  var arg = callArgs(input)
  let owner = arg.stringValue
  skip arg
  let label = arg.stringValue
  skip arg
  template check(sym: NifCursor) =
    if sym.kind != Symbol or moduleId(sym.symText) != owner:
      bad(input, "cannot resolve " & label & "; export the handler from the model module")
  case owner
  of "deserWith":
    # The instance can belong to the caller. Check the module of the
    # declaring type, not the module that emitted the specialization.
    let codec = arg
    let error = "unsupported deserWith expression on " & label & "; declare the codec type in the model module"
    if codec.kind != Symbol: bad(codec, error)
    skip arg
    let modelModule = arg.stringValue
    let decl = findDecl(defs, codec.symId)
    if not decl.hasMore: return needTypes(codec.symId)
    if decl.stmtKind != TypeS or decl.asTypeDecl.sourceModule != modelModule: bad(codec, error)
  of ".":
    # A missing field can turn `obj.name` into a call to a client proc.
    if arg.exprKind notin {DotX, DdotX, TupatX}:
      var receiver = arg
      skip receiver
      var typ = receiver
      skip typ
      var member = false
      if arg.kind == Symbol and receiver.kind == Symbol and typ.kind == Symbol:
        # Only a type alias may stand between a type selector and its owner.
        var cursor = receiver
        var seen: seq[SymId] = @[]
        while cursor.kind == Symbol and cursor.symId notin seen:
          seen.add cursor.symId
          let decl = findDecl(defs, cursor.symId)
          if not decl.hasMore: return needTypes(cursor.symId)
          if decl.stmtKind != TypeS: break
          if cursor.symId == typ.symId:
            member = containsMember(decl.asTypeDecl.body, arg.symId)
            break
          cursor = decl.asTypeDecl.body
      if not member: bad(arg, "expected a field in " & label & "; use a model-local factory")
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

proc qualifier(n: NifCursor; s: Scope; callable: bool): string =
  # Only these namespaces have an identity we can establish independently
  # of the client's imports. Other dot roots must denote a value.
  if n.exprKind == DotX and n.firstChild.kind == Ident:
    let name = n.firstChild.identText
    if name == "system": return systemModule()
    if name == "opt": return optModule()
    # The model's short name is allowed on named hooks and calls. A bare
    # value selector never infers a module from the source filename.
    if callable and name & ".nim" == n.filename: return s.owner
  result = ""

proc unsupported(n: NifCursor; s: Scope): NifCursor =
  var err = errorTree("sersir: unsupported " & s.role & " expression on " & s.label &
      "; use a named model-local provider", n.info)
  snapshot(err)

proc modelName(dest: var NifBuilder; s: Scope; n: NifCursor) =
  # The self-module identifier can itself be shadowed. In the declaration
  # module, query the bare name and retain only symbols owned by that module.
  if s.module != alias(s.owner): dest.addSubtree n
  else: dest.addSubtree qualified(s.module, n)

proc lookup(dest: var NifBuilder; s: Scope; n: NifCursor; scopes: var NifCursor; probe, call: bool) =
  # Request the qualified names as typed arguments. Absent names have no
  # symbol. Keep the first visible value, but pass *all* callable candidates
  # to sem in a closed choice: +(Money, Money) must not shadow system.+ on int.
  if probe:
    dest.modelName(s, n)
    dest.addSubtree qualified("system", n)
    dest.addSubtree qualified(alias(optModule()), n)
    return
  var symbols: seq[NifCursor] = @[]
  for owner in [s.owner, systemModule(), optModule()]:
    let candidate = scopes
    skip scopes
    if not call and symbols.len != 0: continue
    template includeSymbol(sym: NifCursor) =
      if sym.kind == Symbol and moduleId(sym.symText) == owner:
        symbols.add sym
      elif s.module == alias(s.owner) or owner != s.owner:
        dest.addSubtree unsupported(n, s)
        return
    if candidate.exprKind in {OchoiceX, CchoiceX}:
      for sym in candidate.children: includeSymbol(sym)
    elif candidate.kind == Symbol: includeSymbol(candidate)
  case symbols.len
  of 0:
    let name = if n.kind == Ident: n.identText else: renderNode(n.firstChild)
    var err = errorTree("sersir: cannot resolve " & s.role & "(" & name & ") on " & s.label &
        "; export the handler from the model module", n.info)
    dest.addSubtree snapshot(err)
  of 1: dest.addSubtree symbols[0]
  else:
    dest.withTree CchoiceX, n.info:
      for sym in symbols: dest.addSubtree sym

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

proc walk(dest: var NifBuilder; c: var Bindings; n: NifCursor; s: Scope;
          scopes: var NifCursor; probe: bool; callable = false) =
  # Collect typed queries and consume their answers in the same order.
  if n.isProvider:
    dest.lookup(s, n, scopes, probe, false)
  elif n.kind != TagLit or n.typeKind in {IT, UT, FT, CT, BoolT} or
      (n.typeKind in {TupleT, ArrayT} and resolvedStructure(n)):
    if not probe: dest.addSubtree n
  elif n.exprKind == DotX:
    let dot = n.asDot
    let owner = qualifier(n, s, callable)
    if not dot.field.isName:
      if not probe: dest.addSubtree unsupported(n, s)
      return
    var receiver = default(NifCursor)
    if owner != "":
      # An imported module symbol belongs to the importing module in NIF.
      # Its semantic type, not its spelling or owner, distinguishes it from
      # a model value with the same name. An absent qualifier can only name
      # one of the explicit namespaces supported above.
      if probe:
        dest.withTree CallS, dot.obj.info:
          dest.bindSym "typeof"
          dest.modelName(s, dot.obj)
        dest.modelName(s, dot.obj)
        return
      let typ = scopes
      skip scopes
      receiver = scopes
      skip scopes
      if receiver.exprKind == ErrX or (typ.kind == TagLit and typ.tagText == "module"):
        dest.addSubtree c.checkedName(s, dot.field, owner)
        return
      if receiver.kind != Symbol or moduleId(receiver.symText) != s.owner:
        dest.addSubtree unsupported(n, s)
        return
    elif probe:
      dest.walk(c, dot.obj, s, scopes, true)
      return
    var field = createTree()
    field.withTree DotX, n.info:
      if receiver.hasMore: field.addSubtree receiver
      else: field.walk(c, dot.obj, s, scopes, false)
      field.addSubtree dot.field
    let value = snapshot(field)
    c.verify(value, ".", s.role & " on " & s.label)
    dest.addSubtree value
  elif (n.exprKind == AtX and not n.firstChild.isName and qualifier(n.firstChild, s, true) == "") or
      (n.tagText in ["kv", "vv"] and not n.firstChild.isName):
    if not probe: dest.addSubtree unsupported(n, s)
  elif n.tagText in ["at", "call", "infix", "prefix", "par", "oconstr", "kv", "vv", "bracket", "tup", "suf",
                     "true", "false", "nil"]:
    var tree = createTree()
    if not probe:
      if n.tagText in ["infix", "prefix"]: tree.openTree("call", n.info)
      else: tree.openTree(n.tagId, n.info)
    var first = true
    for child in n.children:
      let head = first and n.tagText in ["at", "call", "oconstr"]
      if first and child.isProvider and n.tagText in ["call", "infix", "prefix"]:
        if probe: dest.lookup(s, child, scopes, true, true)
        else: tree.lookup(s, child, scopes, false, true)
      elif (first and n.tagText in ["kv", "vv"]) or (not first and s.role == "default(T)"):
        # Labels and the semantic type in the synthesized default(T) call
        # are not user expressions. Preserve them without another lookup.
        if not probe: tree.addSubtree child
      elif probe: dest.walk(c, child, s, scopes, true, head)
      else: tree.walk(c, child, s, scopes, false, head)
      first = false
    if not probe:
      tree.closeTree()
      let value = snapshot(tree)
      if n.exprKind == AtX: c.verify(value, "[]", s.role & " on " & s.label)
      dest.addSubtree value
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
    var scopes = default(NifCursor)
    call.walk(c, n, s, scopes, true)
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
  if role == "deserWith" and n.kind == Symbol:
    c.verify(n, "deserWith", opts.label, opts.source)
    return n
  let s = c.scope(n, opts, role)
  var head = if n.exprKind == AtX: n.firstChild else: n
  if head.isName: result = c.checkedName(s, head, s.owner)
  elif qualifier(head, s, true) == s.owner:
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

proc implicitDefault*(c: var Bindings; f: Field): NifCursor =
  var call = createTree()
  call.withTree CallS, f.decl.name.info:
    call.addIdent "default"
    call.addSubtree f.decl.typ
  result = c.expression(snapshot(call), c.scope(f.decl.name, f.opts, "default(T)"))

proc codecOperation*(c: var Bindings; f: Field; operation: string): NifCursor =
  # The codec witness and both operations form one explicit selection.
  # A substituted type can carry the caller's location, unlike the field.
  let s = c.scope(f.decl.name, f.opts, "deserWith")
  var name = createTree()
  name.withTree DotX, f.opts.codec.info:
    name.addIdent s.module
    name.addIdent operation
  result = snapshot(name)
  c.verify(result, s.owner, "deserWith " & operation & " on " & s.label)
