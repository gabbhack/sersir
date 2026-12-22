## Pragma arguments are syntax, not typed expressions. Keep a closed grammar
## here. Only sem chooses overloads and types; never look up a free name in
## the client or pass an unrecognized subtree through unchanged.
import plugins, schema, markers, probes
import std/strutils
from std/opt import Opt

type
  Bindings* = object
    client*: string
    imports: seq[string]
    prelude, queries, receivers, checks: seq[NifCursor]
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
    c.prelude.add snapshot(node)

proc scope(c: var Bindings; n: NifCursor; opts: Options; role: string): Scope =
  # The import is relative to the pragma's file, not to the client or plugin.
  Scope(module: c.localModule(n, opts.source, n.filename), owner: opts.source, label: opts.label, role: role)

proc isName(n: NifCursor): bool = n.kind == Ident or n.exprKind == QuotedX

proc ungroup*(n: NifCursor): NifCursor =
  # Only in callee position. Keep tuples and argument syntax intact.
  result = n
  while result.exprKind == ParX: result = result.firstChild

proc isProvider*(n: NifCursor): bool =
  n.isName and not (n.kind == Ident and n.identText in ["true", "false", "nil"])

proc qualified(module: string; n: NifCursor): NifCursor =
  var q = createTree()
  q.withTree DotX, n.info:
    q.addIdent module
    q.addSubtree n
  snapshot(q)

proc verify(checks: var seq[NifCursor]; candidate: NifCursor; owner, label: string; codecModule = "") =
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
  checks.add snapshot(check)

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
  else: bad(input, "invalid binding check")
  result = createTree()
  result.withTree StmtsS, input.info: discard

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

# First pass: put a reference in the skeleton and a qualified lookup in a
# template. Ordinary typed arguments cannot carry a lone template or magic
# ("must be called"). An untyped argument defers the call but not lookup.
proc request(c: var Bindings; module: string; n: NifCursor): int =
  result = c.queries.len
  if module == "": c.queries.add n
  else: c.queries.add qualified(module, n)

proc reference(c: var Bindings; s: Scope; n: NifCursor; owner = ""): NifCursor =
  var refNode = createTree()
  refNode.openTree("ssRef", n.info)
  let name = if n.kind == Ident: n.identText else: renderNode(n.firstChild)
  refNode.addSubtree n
  let message = if s.role == "deserWith" and name in ["serialize", "deserialize"]: s.role & " " & name else: s.role &
      "(" & name & ")"
  refNode.addStrLit message & " on " & s.label
  # A reference carries the diagnostic and one or more lookup groups.
  # Within a group, try the next spelling only if the previous one failed.
  for id in [s.owner, systemModule(), optModule()]:
    if owner != "" and id != owner: continue
    let module = if id == s.owner: s.module elif id == systemModule(): "system" else: alias(id)
    refNode.addStrLit id
    refNode.addStrLit module
    refNode.addIntLit c.request(module, n)
    # The self-module may be shadowed (e.g. const settings in settings.nim).
    if id == s.owner and s.module != alias(s.owner): refNode.addIntLit c.request("", n)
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

proc walk(c: var Bindings; node: NifCursor; s: Scope; callable = false): NifCursor =
  let n = if callable: node.ungroup else: node
  if n.isProvider: return c.reference(s, n)
  if n.kind != TagLit or n.typeKind in {IT, UT, FT, CT, BoolT} or
      (n.typeKind in {TupleT, ArrayT} and resolvedStructure(n)):
    return n
  var tree = createTree()
  if n.exprKind == DotX:
    let dot = n.asDot
    if not dot.field.isName: return unsupported(n, s)
    let owner = qualifier(n, s, callable)
    if owner != "":
      # An imported module symbol belongs to the importing module in NIF.
      # Only its semantic type distinguishes it from a same-named value.
      let obj = if s.module == alias(s.owner): qualified(s.module, dot.obj) else: dot.obj
      tree.openTree("ssDot", n.info)
      tree.addIntLit c.receivers.len
      c.receivers.add obj
      tree.addStrLit s.owner
      tree.addStrLit s.role & " on " & s.label
      tree.addSubtree c.reference(s, dot.field, owner)
      tree.addSubtree dot.field
      tree.closeTree()
      return snapshot(tree)
    tree.withTree DotX, n.info:
      tree.addSubtree c.walk(dot.obj, s)
      tree.addSubtree dot.field
    result = snapshot(tree)
    c.checks.verify(result, ".", s.role & " on " & s.label)
  elif (n.exprKind == AtX and not n.firstChild.ungroup.isName and qualifier(n.firstChild.ungroup, s, true) == "") or
      (n.tagText in ["kv", "vv"] and not n.firstChild.isName):
    return unsupported(n, s)
  elif n.tagText in ["at", "call", "infix", "prefix", "par", "oconstr", "kv", "vv", "bracket", "tup", "suf",
                     "true", "false", "nil"]:
    if n.tagText in ["infix", "prefix"]: tree.openTree("call", n.info)
    else: tree.openTree(n.tagId, n.info)
    var first = true
    for child in n.children:
      if (first and n.tagText in ["kv", "vv"]) or (not first and s.role == "default(T)"):
        tree.addSubtree child
      else:
        tree.addSubtree c.walk(child, s, first and n.tagText in ["at", "call", "oconstr"])
      first = false
    tree.closeTree()
    result = snapshot(tree)
    if n.exprKind == AtX: c.checks.verify(result, "[]", s.role & " on " & s.label)
  else: result = unsupported(n, s)

proc expression(c: var Bindings; n: NifCursor; s: Scope): NifCursor =
  if n.kind != TagLit and not n.isProvider: return n
  discard c.localModule(n, optModule(), "std/opt")
  c.walk(n, s)

proc bindBody*(dest: var NifBuilder; c: Bindings; body: NifCursor) =
  dest.withTree StmtsS, body.info:
    for node in c.prelude: dest.addSubtree node
    if c.queries.len == 0:
      for check in c.checks: dest.addSubtree check
      dest.addSubtree body
    else:
      dest.withTree CallS, body.info:
        dest.bindSym "ssBindExpr"
        dest.addStrLit c.client
        # Nimony also probes untyped arguments during overload resolution.
        # Keep the incomplete body dormant until all references are bound.
        dest.withTree WhenS, body.info:
          dest.withTree ElifU, body.info:
            dest.withTree FalseX, body.info: discard
            dest.withTree StmtsS, body.info:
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
        for r in c.receivers:
          dest.withTree CallS, r.info:
            dest.bindSym "typeof"
            dest.addSubtree r
          dest.addSubtree r

type Answers = object
  names, types, receivers: seq[NifCursor]
  declarations: NifCursor
  applied: seq[SymId]
  anchor, client: string
  checks, deferred: seq[NifCursor]

proc candidates(a: Answers; n: NifCursor; call: bool): tuple[syms: seq[NifCursor]; local: int; module: string] =
  result = (syms: @[], local: 0, module: "")
  var arg = n.firstChild
  skip arg
  skip arg
  var first = true
  # Filter by semantic module ID, even on the self-lookup fallback.
  # Values shadow imports; calls also need the imported overloads.
  while arg.hasMore:
    let owner = arg.stringValue
    skip arg
    var module = arg.stringValue
    skip arg
    let start = result.syms.len
    while arg.hasMore and arg.kind == IntLit:
      let head = a.names[int(arg.intValue)]
      skip arg
      if result.syms.len != start: continue
      if head.exprKind in {OchoiceX, CchoiceX}:
        for sym in head.children:
          if sym.kind == Symbol and moduleId(sym.symText) == owner: result.syms.add sym
      elif head.kind == Symbol and moduleId(head.symText) == owner: result.syms.add head
      if result.syms.len > start and start == 0: result.module = module
      module = ""
    if first: result.local = result.syms.len
    if not call and result.syms.len > 0: break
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
    if closed:
      # Even cchoice gets attached operations from the first symbol's
      # basename under `at`. Supply a non-callable symbol with a compiler-
      # only basename (like Nimony's `kind field), not an ambient name.
      if a.anchor == "": a.anchor = "`" & genSym().symText
      tree.addSymUse a.anchor, n.info
    for sym in syms: tree.addSubtree sym
  snapshot(tree)

proc dot(a: var Answers; n: NifCursor): NifCursor =
  var arg = n.firstChild
  let index = int(arg.intValue)
  let receiver = a.receivers[index]
  let typ = a.types[index]
  skip arg
  let owner = arg.stringValue
  skip arg
  let label = arg.stringValue
  skip arg
  if receiver.exprKind == ErrX or (typ.kind == TagLit and typ.tagText == "module"): return arg
  if receiver.kind != Symbol or moduleId(receiver.symText) != owner:
    var err = errorTree("sersir: unsupported selector in " & label, n.info)
    return snapshot(err)
  skip arg
  var field = createTree()
  field.withTree DotX, n.info:
    field.addSubtree receiver
    field.addSubtree arg
  result = snapshot(field)
  a.checks.verify(result, ".", label)

proc replace(dest: var NifBuilder; a: var Answers; n: NifCursor; call = false)

proc bindCall(dest: var NifBuilder; a: var Answers; n: NifCursor) =
  var head = n.firstChild
  if head.kind == TagLit and head.tagText == "ssDot": head = a.dot(head)
  var name = head
  if head.exprKind == AtX: name = head.firstChild
  if name.kind == TagLit and name.tagText == "ssDot": name = a.dot(name)
  var args = n.firstChild
  skip args
  var tail = createTree()
  tail.withTree StmtsS, n.info:
    while args.hasMore:
      tail.replace(a, args)
      skip args
  let params = snapshot(tail)
  template plainCall() =
    dest.withTree CallS, n.info:
      dest.replace(a, head)
      for param in params.children: dest.addSubtree param
  if name.kind != TagLit or name.tagText != "ssRef":
    plainCall()
    return
  let found = a.candidates(name, true)
  if head.exprKind == AtX and found.syms.len > 0:
    # Id[T](v) and pick[T](v) parse alike. A conversion needs the type
    # itself; a routine specialization needs the closed-choice guard.
    let id = found.syms[0].symId
    if not a.declarations.firstChild.hasMore:
      if id notin a.applied: a.applied.add id
    elif findTypeDecl(a.declarations, id).hasMore:
      plainCall()
      return
  let mixed = found.local > 0 and found.local < found.syms.len and
    moduleId(found.syms[0].symText) != a.client
  template emit(dest: var NifBuilder; syms: untyped) =
    dest.withTree CallS, n.info:
      if head.exprKind == AtX:
        dest.withTree AtX, head.info:
          dest.addSubtree a.choice(name, syms, true)
          var typ = head.firstChild
          skip typ
          while typ.hasMore:
            dest.replace(a, typ)
            skip typ
      elif not mixed and syms.len == 1 and found.module != "":
        dest.addSubtree qualified(found.module, name.firstChild)
      else: dest.addSubtree a.choice(name, syms, true)
      for param in params.children: dest.addSubtree param
  if mixed:
    # Keep one definition per nested call. Copying an entire nested probe
    # into each alternative would grow exponentially with nesting depth.
    let local = found.syms[0 ..< found.local]
    let library = found.syms[found.local .. ^1]
    var marker = createTree()
    if head.exprKind == AtX: marker.bindSym "ssExplicit"
    else: marker.bindSym "ssExact"
    var control: seq[NifCursor] = @[]
    for sym in snapshot(marker).children: control.add sym
    for param in params.children:
      if param.otherKind == VvU:
        var labels = createTree()
        if head.exprKind == AtX: labels.bindSym "ssExplicitLabels"
        else: labels.bindSym "ssLabels"
        for sym in snapshot(labels).children: control.add sym
        break
    let id = genSym()
    var runner = createTree()
    runner.withTree TemplateS, n.info:
      runner.addSymDef id, n.info
      runner.addEmptyNode3()
      runner.withTree ParamsU, n.info: discard
      runner.withTree UntypedT, n.info: discard
      runner.addEmptyNode2()
      runner.withTree StmtsS, n.info:
        runner.withTree CallS, n.info:
          runner.bindSym "ssPrefer"
          emit(runner, local)
          emit(runner, library)
          emit(runner, control)
          emit(runner, local & control)
          emit(runner, library & control)
          emit(runner, found.syms)
    a.deferred.add snapshot(runner)
    dest.withTree CallS, n.info: dest.addSymUse id, n.info
  else: emit(dest, found.syms)

proc replace(dest: var NifBuilder; a: var Answers; n: NifCursor; call = false) =
  if n.kind != TagLit: dest.addSubtree n
  elif n.tagText == "call" and n.firstChild.kind == TagLit and n.firstChild.tagText in ["at", "ssRef", "ssDot"]:
    dest.bindCall(a, n)
  elif n.tagText == "ssDot":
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
  for item in args.firstChild.asRoutine.body.children:
    if item.stmtKind == CallS: a.names.add item.firstChild
    else: a.names.add item
  skip args
  while args.hasMore:
    a.types.add args
    skip args
    a.receivers.add args
    skip args
  var resolved = createTree()
  resolved.replace(a, body)
  if a.applied.len > 0:
    # needTypes omits routines. Include a known type so even an all-routine
    # batch has a distinguishable second round.
    var known = createTree()
    known.bindSym "Opt"
    a.applied.add snapshot(known).symId
    return needTypes(a.applied)
  result = createTree()
  result.withTree StmtsS, input.info:
    if a.anchor != "":
      result.withTree ConstS, input.info:
        result.addSymDef a.anchor, input.info
        result.addEmptyNode3()
        result.addIntLit 0
    for decl in a.deferred: result.addSubtree decl
    for check in a.checks: result.addSubtree check
    result.addSubtree snapshot(resolved)

proc hook*(c: var Bindings; node: NifCursor; opts: Options; role: string): NifCursor =
  let n = node.ungroup
  if role == "deserWith" and n.kind == Symbol:
    c.checks.verify(n, "deserWith", opts.label, opts.source)
    return n
  let s = c.scope(n, opts, role)
  let head = if n.exprKind == AtX: n.firstChild.ungroup else: n
  if head.isName: result = c.reference(s, head, s.owner)
  elif qualifier(head, s, true) == s.owner:
    var name = head.firstChild
    skip name
    if not name.isName: return unsupported(n, s)
    result = c.reference(s, name, s.owner)
  else: return unsupported(n, s)
  if n.exprKind == AtX:
    var app = createTree()
    app.openTree(n.tagId, n.info)
    app.addSubtree result
    var arg = n.firstChild
    skip arg
    while arg.hasMore:
      app.addSubtree c.expression(arg, s)
      skip arg
    app.closeTree()
    result = snapshot(app)
    c.checks.verify(result, "[]", role & " on " & s.label)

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
  name.addIdent operation
  result = c.reference(s, snapshot(name), s.owner)
