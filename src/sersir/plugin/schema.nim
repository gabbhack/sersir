## Parse the original NIF first; then resolve names and validate the wire schema.
import plugins
import std/strutils

type
  SchemaError* = ref object of Exception
    where*: LineInfo
  Options* = object
    writeName, readName, style: string
    renameWrite, renameRead, privateWrite, privateRead: bool
    aliases: seq[string]
    noWrite*, noRead*, hasDefault*, untagged*: bool
    fallback*, predicate*, writer*, reader*, codec*, unknown*: NifCursor
  Field* = object
    decl*: Local
    opts*: Options
    name*, output*: string
    inputs*: seq[string]
    gate*: int             # 0 = shared, otherwise an Arm.id
    payload*: bool        # bound by a native sum pattern
    discriminator*: bool
  Arm* = object
    id*: int
    labels*: seq[NifCursor]
    empty*: bool
  Choice* = object
    tag*: int              # field index
    arms*: seq[Arm]
  Layout* = object
    ctor*: NifCursor       # empty for a regular object
    wire*: string
    fields*: seq[Field]
    choices*: seq[Choice]
    gates*: int
    namedOnly*: bool
  Schema* = object
    decl*: TypeDecl
    name*: string
    opts*: Options
    layouts*: seq[Layout]

proc bad(n: NifCursor; msg: string) {.raises: SchemaError, noreturn.} =
  raise SchemaError(msg: "serde: " & msg, where: n.info)

proc spelling*(n: NifCursor): string {.raises: SchemaError.} =
  if n.kind == Ident: return n.identText
  if n.kind == TagLit and n.tagText == "quoted":
    let c = n.firstChild
    if c.kind == Ident: return c.identText
  bad(n, "expected an identifier")

func restyle(name, style: string): string =
  if style == "": return name
  let delimiter = case style
    of "SnakeCase", "UpperSnakeCase": "_"
    of "CobolCase", "KebabCase", "TrainCase": "-"
    of "PathCase": "/"
    of "PlainCase": " "
    else: ""
  result = ""
  var first = true
  for ch in name:
    if ch in {'_', '-'}:
      first = true
    else:
      let start = first or ch in {'A'..'Z'}
      if start and result.len != 0: result.add delimiter
      if style in ["UpperSnakeCase", "CobolCase"] or
          (start and (style in ["PascalCase", "TrainCase"] or
           (style == "CamelCase" and result.len != 0))):
        result.add toUpperAscii(ch)
      else: result.add toLowerAscii(ch)
      first = false

proc styleName(n: NifCursor): string {.raises: SchemaError.} =
  result = spelling(n)
  case result
  of "CamelCase", "CobolCase", "KebabCase", "PascalCase", "PathCase",
     "SnakeCase", "PlainCase", "TrainCase", "UpperSnakeCase": discard
  else: bad(n, "unknown name style " & result)

proc wireName(n: NifCursor; name: string): string {.raises: SchemaError.} =
  if n.kind == StrLit: return n.stringValue
  result = restyle(name, styleName(n))

proc options(pragmas: NifCursor; name: string; onType: bool): Options {.raises: SchemaError.} =
  result = default(Options)
  var used: seq[string] = @[]
  for p in pragmas.children:
    var head = p
    var args: seq[NifCursor] = @[]
    if p.kind == TagLit:
      if p.tagText notin ["call", "kv"]: bad(p, "expected a pragma")
      head = p.firstChild
      var a = head
      skip a
      while a.hasMore:
        args.add a
        skip a
    let key = spelling(head)
    if onType and key in ["inheritable", "final", "acyclic"]: continue
    if key in used: bad(p, "duplicate pragma " & key)
    used.add key
    let needsType = key in ["skipPrivate", "skipPrivateSerializing", "skipPrivateDeserializing", "renameAll", "onUnknownKeys"]
    if key != "defaultValue" and needsType != onType: bad(p, "misplaced pragma " & key)
    case key
    of "skipped", "skipSerializing", "skipDeserializing", "untagged", "skipPrivate",
       "skipPrivateSerializing", "skipPrivateDeserializing":
      if args.len != 0: bad(p, key & " takes no arguments")
    of "defaultValue":
      if args.len > 1: bad(p, "defaultValue takes at most one argument")
    of "aliases":
      if args.len == 0: bad(p, "aliases requires at least one name")
    else:
      if args.len != 1: bad(p, key & " requires one argument")
    case key
    of "renameAll": result.style = styleName(args[0])
    of "renamed", "renameSerialize", "renameDeserialize":
      let wire = wireName(args[0], name)
      if key != "renameDeserialize":
        if result.renameWrite: bad(p, "conflicting write names")
        result.renameWrite = true
        result.writeName = wire
      if key != "renameSerialize":
        if result.renameRead: bad(p, "conflicting read names")
        result.renameRead = true
        result.readName = wire
    of "aliases":
      for a in args: result.aliases.add wireName(a, name)
    of "skipPrivate":
      result.privateWrite = true
      result.privateRead = true
    of "skipPrivateSerializing": result.privateWrite = true
    of "skipPrivateDeserializing": result.privateRead = true
    of "skipped":
      result.noWrite = true
      result.noRead = true
    of "skipSerializing": result.noWrite = true
    of "skipDeserializing": result.noRead = true
    of "skipSerializeIf": result.predicate = args[0]
    of "serializeWith": result.writer = args[0]
    of "deserializeWith": result.reader = args[0]
    of "deserWith": result.codec = args[0]
    of "onUnknownKeys": result.unknown = args[0]
    of "defaultValue":
      result.hasDefault = true
      if args.len == 1: result.fallback = args[0]
    of "untagged": result.untagged = true
    else: bad(p, "unknown pragma " & key)
  if result.renameRead and result.aliases.len != 0:
    bad(pragmas, "aliases conflicts with renameDeserialize or renamed")
  if result.codec.hasMore and (result.writer.hasMore or result.reader.hasMore):
    bad(pragmas, "deserWith conflicts with directional hooks")

proc addField(m: var Layout; owner: Options; n: NifCursor; gate: int; payload, discriminator: bool) {.raises: SchemaError.} =
  if n.otherKind != FldU: bad(n, "expected a plain field")
  let decl = n.asLocal
  let name = spelling(decl.name)
  var o = options(decl.pragmas, name, false)
  if o.untagged:
    if not discriminator: bad(n, "untagged requires a discriminator")
    for p in decl.pragmas.children:
      if p.kind != Ident or p.identText != "untagged": bad(p, "untagged excludes other tag annotations")
    o.noWrite = true
    o.noRead = true
  if decl.exported.kind == DotToken:
    o.noWrite = o.noWrite or owner.privateWrite
    o.noRead = o.noRead or owner.privateRead
  if discriminator and not o.untagged and (o.noWrite or o.noRead or o.predicate.hasMore):
    bad(n, "cannot skip a discriminator; use untagged")
  if not o.hasDefault and not discriminator:
    o.hasDefault = owner.hasDefault
    o.fallback = owner.fallback
  let normal = restyle(name, owner.style)
  let output = if o.renameWrite: o.writeName else: normal
  var inputs: seq[string] = @[]
  if o.aliases.len != 0:
    inputs.add name
    for a in o.aliases:
      if a notin inputs: inputs.add a
  else: inputs.add(if o.renameRead: o.readName else: normal)
  for other in m.fields:
    if not other.opts.noWrite and not o.noWrite and output == other.output:
      bad(n, "duplicate write name: " & output)
    for key in inputs:
      if key in other.inputs: bad(n, "duplicate read name: " & key)
  if o.noRead != o.noWrite or o.predicate.hasMore: m.namedOnly = true
  m.fields.add Field(name: name, decl: decl, opts: o, inputs: inputs, output: output,
    gate: gate, payload: payload, discriminator: discriminator)

type
  Binding = object
    key: string
    value: NifCursor
  Part = object
    owner: Options
    body: NifCursor

proc substitute(dest: var NifBuilder; n: NifCursor; env: seq[Binding]) =
  # Substitute type arguments simultaneously, not by repeated text replacement.
  if n.kind == Ident:
    for b in env:
      if n.identText == b.key:
        dest.addSubtree b.value
        return
  if n.otherKind == FldU:
    let f = n.asLocal
    dest.withTree FldU, n.info:
      dest.addSubtree f.name
      dest.addSubtree f.exported
      dest.substitute(f.pragmas, env)
      dest.substitute(f.typ, env)
      dest.substitute(f.val, env)
  elif n.kind == TagLit:
    dest.openTree(n.tagId, n.info)
    for child in n.children: dest.substitute(child, env)
    dest.closeTree()
  else: dest.addSubtree n

proc specialize(n: NifCursor; env: seq[Binding]): NifCursor =
  if env.len == 0: return n
  var tree = createTree()
  tree.substitute(n, env)
  result = snapshot(tree)

proc lookup(declarations: NifCursor; name: string): NifCursor {.raises: SchemaError.} =
  for n in declarations.children:
    if n.stmtKind == TypeS and spelling(n.asTypeDecl.name) == name: return n
  result = default(NifCursor)

proc collect(parts: var seq[Part]; declarations: NifCursor; decl: TypeDecl;
             env: seq[Binding]; path: seq[string]) {.raises: SchemaError.} =
  let name = spelling(decl.name)
  if name in path: bad(decl.name, "inheritance cycle at " & name)
  var body = decl.body
  if body.typeKind == RefT: body = body.firstChild
  if body.typeKind != ObjectT: bad(body, "expected an object, ref object or enum")
  body = specialize(body, env)
  let parent = body.firstChild
  if parent.kind != DotToken:
    var base = parent
    var args: seq[NifCursor] = @[]
    if parent.kind == TagLit and parent.tagText == "at":
      base = parent.firstChild
      var a = base
      skip a
      while a.hasMore:
        args.add a
        skip a
    let parentName = spelling(base)
    if parentName != "RootObj":
      let node = lookup(declarations, parentName)
      if not node.hasMore: bad(base, "declare base " & parentName & " in the same serde block")
      let ancestor = node.asTypeDecl
      var bindings: seq[Binding] = @[]
      for param in ancestor.typevars.children:
        let local = param.asLocal
        var arg = local.val
        if bindings.len < args.len: arg = args[bindings.len]
        elif arg.kind != DotToken: arg = specialize(arg, bindings)
        else: bad(parent, "missing base type argument")
        bindings.add Binding(key: spelling(local.name), value: arg)
      if bindings.len < args.len: bad(parent, "extra base type argument")
      parts.collect(declarations, ancestor, bindings, path & @[name])
  parts.add Part(owner: options(specialize(decl.pragmas, env), name, true), body: body)

proc labelName(n: NifCursor): string {.raises: SchemaError.} =
  if n.kind == TagLit and n.tagText == "dot": return spelling(n.asDot.field)
  result = spelling(n)

proc ident(name: string): NifCursor =
  var t = createTree()
  t.addIdent name
  result = snapshot(t)

proc remaining(tag, declarations: NifCursor; arms: seq[Arm]): seq[NifCursor] {.raises: SchemaError.} =
  # A constant selector lets the constructor initialize only live fields.
  var names: seq[NifCursor] = @[]
  if tag.kind == Ident and tag.identText == "bool":
    names = @[ident("false"), ident("true")]
  elif tag.kind == Ident:
    let node = lookup(declarations, tag.identText)
    if node.hasMore and node.asTypeDecl.body.typeKind == EnumT:
      for item in node.asTypeDecl.body.children:
        if item.kind == TagLit: names.add item.asLocal.name
  var used: seq[string] = @[]
  for arm in arms:
    for label in arm.labels: used.add labelName(label)
  result = @[]
  for name in names:
    if spelling(name) notin used: result.add name

proc addItem(m: var Layout; declarations: NifCursor; owner: Options;
             n: NifCursor; gate: int; payload: bool) {.raises: SchemaError.}

proc addCase(m: var Layout; declarations: NifCursor; owner: Options;
             n: NifCursor; gate: int) {.raises: SchemaError.} =
  var part = n.firstChild
  if part.otherKind != FldU or part.asLocal.name.kind == DotToken:
    bad(n, "native sum case must be at object level")
  let idx = m.choices.len
  let tag = m.fields.len
  m.addField(owner, part, gate, false, true)
  m.choices.add Choice(tag: tag)
  let inferred = m.fields[tag].opts.untagged
  if inferred: m.namedOnly = true
  var emptyCount = 0
  skip part
  while part.hasMore:
    var body = part.firstChild
    inc m.gates
    var arm = Arm(id: m.gates)
    if part.tagText == "of":
      for label in body.children: arm.labels.add label
      skip body
    else:
      arm.labels = remaining(m.fields[tag].decl.typ, declarations, m.choices[idx].arms)
      if arm.labels.len == 0: bad(part, "else needs a bool or an enum declared in this serde block")
    if inferred and arm.labels.len != 1: bad(part, "untagged needs one selector per branch")
    let first = m.fields.len
    m.addItem(declarations, owner, body, arm.id, false)
    if inferred:
      var anchored = false
      arm.empty = true
      for i in first ..< m.fields.len:
        let f = m.fields[i]
        if f.opts.noRead and f.opts.noWrite: continue
        arm.empty = false
        if f.gate == arm.id and not f.opts.noRead and not f.opts.noWrite and
            not f.opts.predicate.hasMore and f.output in f.inputs: anchored = true
      if not arm.empty and not anchored: bad(part, "untagged branch needs a stable visible key")
      if arm.empty: inc emptyCount
    m.choices[idx].arms.add arm
    skip part
  if emptyCount > 1: bad(n, "untagged has multiple empty branches")

proc addItem(m: var Layout; declarations: NifCursor; owner: Options;
             n: NifCursor; gate: int; payload: bool) {.raises: SchemaError.} =
  if n.otherKind == FldU: m.addField(owner, n, gate, payload, false)
  elif n.stmtKind == StmtsS:
    for item in n.children: m.addItem(declarations, owner, item, gate, payload)
  elif n.stmtKind == CaseS and not payload: m.addCase(declarations, owner, n, gate)
  elif n.kind != TagLit or n.tagText != "nil": bad(n, "expected a field or case")

proc native(n: NifCursor): bool =
  result = n.stmtKind == CaseS and n.firstChild.asLocal.name.kind == DotToken

proc layout(parts: seq[Part]; declarations, ctor, payload: NifCursor): Layout {.raises: SchemaError.} =
  result = Layout(ctor: ctor)
  for part in parts:
    var item = part.body.firstChild
    skip item
    while item.hasMore:
      if native(item):
        result.wire = restyle(spelling(ctor), part.owner.style)
        result.addItem(declarations, part.owner, payload, 0, true)
      else: result.addItem(declarations, part.owner, item, 0, false)
      skip item

proc analyze*(n, declarations: NifCursor): Schema {.raises: SchemaError.} =
  if n.stmtKind != TypeS: bad(n, "only type declarations belong in a serde block")
  let decl = n.asTypeDecl
  result = Schema(decl: decl, name: spelling(decl.name))
  if decl.body.typeKind == EnumT:
    if decl.pragmas.kind != DotToken: bad(decl.name, "annotations require an object declaration")
    return
  if decl.body.kind == Ident or (decl.body.kind == TagLit and decl.body.tagText in ["at", "dot"]):
    bad(decl.name, "declare aliases in a client module, outside serde")
  var parts: seq[Part] = @[]
  parts.collect(declarations, decl, @[], @[])
  result.opts = parts[parts.len-1].owner
  var sum = default(NifCursor)
  for part in parts:
    var field = part.body.firstChild
    skip field
    while field.hasMore:
      if native(field):
        if sum.hasMore: bad(field, "multiple native sum sections")
        sum = field
      skip field
  if not sum.hasMore:
    result.layouts.add layout(parts, declarations, sum, sum)
  else:
    var arm = sum.firstChild
    skip arm
    while arm.hasMore:
      if arm.tagText != "of": bad(arm, "expected a sum constructor")
      var payload = arm.firstChild
      skip payload
      for ctor in arm.firstChild.children:
        let branch = layout(parts, declarations, ctor, payload)
        for prev in result.layouts:
          if prev.wire == branch.wire: bad(ctor, "duplicate constructor name: " & branch.wire)
        result.layouts.add branch
      skip arm
