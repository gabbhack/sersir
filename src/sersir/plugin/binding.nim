## Pragma arguments are syntax, not typed expressions. Keep a closed grammar
## here. Only sem chooses overloads and types; never look up a free name in
## the client or pass an unrecognized subtree through unchanged.
import plugins, schema, markers, probes
import std/strutils
from std/opt import Opt

type
  Bindings* = object
    client*: string
    anchor: string
    imports: seq[string]
    prelude, queries, addresses, receivers, checks: seq[NifCursor]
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

# On this compiler even a closed choice is extended with operations
# attached to the arguments under its first symbol's basename. Lead it
# with a non-callable symbol in the compiler-only namespace. Share one
# such constant across all closed calls in this scope.
proc ensureAnchor(anchor: var string) =
  if anchor == "": anchor = "`" & genSym().symText

proc addAnchor(tree: var NifBuilder; anchor: var string; info: LineInfo) =
  ensureAnchor(anchor)
  tree.addSymUse anchor, info

proc declareAnchor(tree: var NifBuilder; anchor: string; info: LineInfo) =
  if anchor != "":
    tree.withTree ConstS, info:
      tree.addSymDef anchor, info
      tree.addEmptyNode3()
      tree.addIntLit 0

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
proc request(c: var Bindings; module: string; n: NifCursor; checkValue = false): int =
  result = c.queries.len
  if module == "": c.queries.add n
  else: c.queries.add qualified(module, n)
  if checkValue: c.addresses.add c.queries[^1]

proc reference(c: var Bindings; s: Scope; n: NifCursor; owner = ""; callable = false): NifCursor =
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
    refNode.addIntLit c.request(module, n, callable and module == alias(s.owner))
    # The self-module may be shadowed (e.g. const settings in settings.nim).
    if id == s.owner and s.module != alias(s.owner):
      refNode.addIntLit c.request("", n, true)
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
  if n.isProvider: return c.reference(s, n, callable = callable)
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
    c.checks.verify(c.anchor, result, ".", s.role & " on " & s.label)
  elif (n.exprKind == AtX and not n.firstChild.ungroup.isName and qualifier(n.firstChild.ungroup, s, true) == "") or
      (n.tagText in ["kv", "vv"] and not n.firstChild.isName):
    return unsupported(n, s)
  elif n.tagText in ["at", "call", "infix", "prefix", "par", "oconstr", "kv", "vv", "bracket", "tup", "suf",
                     "true", "false", "nil"]:
    # Walk the normalized call so operator values get the same addr probe
    # as a callee written with backticks.
    let tag = if n.tagText in ["infix", "prefix"]: "call" else: n.tagText
    tree.openTree(tag, n.info)
    var first = true
    for child in n.children:
      if (first and tag in ["kv", "vv"]) or (not first and s.role == "default(T)"):
        tree.addSubtree child
      else:
        tree.addSubtree c.walk(child, s, first and tag in ["at", "call", "oconstr"])
      first = false
    tree.closeTree()
    result = snapshot(tree)
    if n.exprKind == AtX: c.checks.verify(c.anchor, result, "[]", s.role & " on " & s.label)
  else: result = unsupported(n, s)

proc expression(c: var Bindings; n: NifCursor; s: Scope): NifCursor =
  if n.kind != TagLit and not n.isProvider: return n
  discard c.localModule(n, optModule(), "std/opt")
  c.walk(n, s)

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
  names, types, receivers: seq[NifCursor]
  declarations: NifCursor
  requested, values: seq[SymId]
  shared: seq[NifCursor]
  typeOfSym: SymId
  checked: seq[bool]
  anchor, client: string
  checks, deferred: seq[NifCursor]

type Candidates = object
  syms: seq[NifCursor]
  local, key: int
  module: string

proc candidates(a: Answers; n: NifCursor; call: bool): Candidates =
  result = Candidates()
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
    # Each source reference has its own queries, even for identical names.
    if first: result.key = int(arg.intValue)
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
    if closed: tree.addAnchor(a.anchor, n.info)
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
  if not a.checked[index]:
    a.checked[index] = true
    a.checks.verify(a.anchor, result, ".", label)

proc replace(dest: var NifBuilder; a: var Answers; n: NifCursor; call = false)

proc arguments(a: var Answers; node: NifCursor): NifCursor =
  # Bind once, before copying any alternatives. Type arguments can contain
  # arbitrary nested calls too, e.g. some[typeof(1 + 2)](1).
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

proc controls(call: BoundCall): seq[NifCursor] =
  var marker = createTree()
  if call.types.hasMore: marker.bindSym "ssExplicit"
  else: marker.bindSym "ssExact"
  result = @[]
  for sym in snapshot(marker).children: result.add sym
  for param in call.params.children:
    if param.otherKind == VvU:
      var labels = createTree()
      if call.types.hasMore: labels.bindSym "ssExplicitLabels"
      else: labels.bindSym "ssLabels"
      for sym in snapshot(labels).children: result.add sym
      break

proc prefer(a: var Answers; call: BoundCall; name: NifCursor; found: Candidates): NifCursor =
  # Select a *declaration*, not a value. A checked template reopens even a
  # closed choice. Only the winning untyped template reaches the caller,
  # with no ranking probes left in its body.
  let local = found.syms[0 ..< found.local]
  let library = found.syms[found.local .. ^1]
  let control = call.controls()
  let id = genSym()
  var select = createTree()
  select.withTree CallS, call.info:
    select.bindSym "ssPrefer"
    for group in [local, library, control, local & control, library & control]:
      select.emit(call, a.choice(name, group, true))
    for group in [local, library, found.syms]:
      select.withTree StmtsS, call.info:
        select.withTree TemplateS, call.info:
          select.addSymDef id, call.info
          select.addEmptyNode3()
          select.withTree ParamsU, call.info: discard
          select.withTree UntypedT, call.info: discard
          select.withTree PragmasU, call.info:
            select.withTree UntypedP, call.info: discard
          select.addEmptyNode()
          select.withTree StmtsS, call.info:
            select.emit(call, a.choice(name, group, true))
  a.deferred.add snapshot(select)
  var use = createTree()
  use.withTree CallS, call.info: use.addSymUse id, call.info
  snapshot(use)

proc bindTypeOf(a: var Answers; call: BoundCall; head: NifCursor): NifCursor =
  # Nimony can recheck an explicit type argument more than once per call.
  # Name the *type*, never the value, so nested f[typeof(...)] stays cheap.
  let id = genSym()
  var decl = createTree()
  decl.withTree TypeS, call.info:
    decl.addSymDef id, call.info
    decl.addEmptyNode3()
    decl.emit(call, head)
  a.deferred.add snapshot(decl)
  var use = createTree()
  use.addSymUse id, call.info
  snapshot(use)

proc valueHead(found: Candidates; name: NifCursor): NifCursor =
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
  # The same source call can occur in a specialization check, a diagnostic
  # probe and the default. Share its bound syntax, not its evaluation.
  if a.shared[found.key].hasMore:
    dest.addSubtree a.shared[found.key]
    return
  let call = a.bindArgs(n)
  if found.syms.len > 0:
    let id = found.syms[0].symId
    if not call.types.hasMore:
      if found.syms.len == 1 and id == a.typeOfSym:
        a.shared[found.key] = a.bindTypeOf(call, found.syms[0])
        dest.addSubtree a.shared[found.key]
        return
      if found.syms.len == 1 and found.module != "":
        dest.emit(call, qualified(found.module, name.firstChild))
        return
      if id in a.values:
        dest.emit(call, found.valueHead(name))
        return
    # T(x), T() and T[U](x) take a type, never a guarded set of routines.
    if not a.declarations.firstChild.hasMore:
      if id notin a.requested: a.requested.add id
      return # This pass only collects requests; arguments have been visited.
    if findTypeDecl(a.declarations, id).hasMore:
      dest.emit(call, found.syms[0])
      return
  if found.local > 0 and found.local < found.syms.len and moduleId(found.syms[0].symText) != a.client:
    a.shared[found.key] = a.prefer(call, name, found)
    dest.addSubtree a.shared[found.key]
  else:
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
  a.shared = newSeq[NifCursor](a.names.len)
  var intrinsic = createTree()
  intrinsic.bindSym "typeof"
  a.typeOfSym = snapshot(intrinsic).symId
  skip args
  while args.hasMore:
    a.types.add args
    skip args
    a.receivers.add args
    skip args
  a.checked = newSeq[bool](a.receivers.len)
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
    for decl in a.deferred: result.addSubtree decl
    for check in a.checks: result.addSubtree check
    result.addSubtree snapshot(resolved)

proc hook*(c: var Bindings; node: NifCursor; opts: Options; role: string): NifCursor =
  let n = node.ungroup
  if role == "deserWith" and n.kind == Symbol:
    c.checks.verify(c.anchor, n, "deserWith", opts.label, opts.source)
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
    c.checks.verify(c.anchor, result, "[]", role & " on " & s.label)

proc wireType*(c: var Bindings; opts: Options): NifCursor =
  c.expression(opts.wire, c.scope(opts.fromHook, opts, "wire type"))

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
