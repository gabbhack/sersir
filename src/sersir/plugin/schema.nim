{.feature: "staticContracts".}
## Validate a specialized, semantic NIF declaration. Keep field types and
## constructor symbols intact, including those from other modules.
import plugins
import std/strutils
from std/opt import Opt
from std/tables import Table
import cost, indices
export indices

type
  SchemaError* = ref object of Exception
    where*: LineInfo
  NameStyle = enum
    Unchanged, CamelCase, CobolCase, KebabCase, PascalCase, PathCase, SnakeCase, PlainCase, TrainCase, UpperSnakeCase
  MissingKind* = enum
    Required, ImplicitDefault, ExplicitDefault, DefaultFactory, RestoreNone
  MissingPolicy* = object
    case kind*: MissingKind
    of ExplicitDefault: expression*: NifCursor
    of DefaultFactory: factory*: NifCursor
    else: discard
  UnknownKind* = enum
    IgnoreExtras, RejectExtras, ReportExtras
  UnknownPolicy* = object
    case kind*: UnknownKind
    of ReportExtras: callback*: NifCursor
    else: discard
  TagKind* = enum
    ExternalTag, InferTag, InternalTag, AdjacentTag
  TagLayout* = object
    case kind*: TagKind
    of ExternalTag, InferTag: discard
    of InternalTag: internal*: string
    of AdjacentTag: tag*, content*: string
  Options* = object
    writeName, readName, origin: string
    style: NameStyle
    owner*, source*, label*: string
    tagging*: TagLayout
    transparent*: bool
    flattenable*: bool
    paired*: bool
    pairedScope*: RecordId
    flatten: bool
    generic, instance: NifCursor
    depth*: int
    renameWrite, renameRead, privateWrite, privateRead: bool
    reading*: bool
    aliases: seq[string]
    noWrite*, noRead*, included*: bool
    missing*: MissingPolicy
    extras*: UnknownPolicy
    withCodec*, viaWire*, ownerNode*: NifCursor
    validator*, predicate*: NifCursor
  FieldRole* = enum
    Ordinary, Discriminator, Payload
  Field* = object
    decl*: Local
    opts*: Options
    name*, output*: string
    inputs*: seq[string]
    parent*: RecordId
    gate*: GateId
    role*: FieldRole
    isRef*, allowNil*: bool
  Arm* = object
    id*: GateId
    labels*: seq[NifCursor]
    empty*: bool
  Choice* = object
    owner*: RecordId
    parentGate*: GateId
    arms*: seq[Arm]
    case native*: bool
    of true: discard
    of false: tag*: FieldId
  Member* = object
    case
    of NestedRecord: recordIndex*: RecordId
    of LeafField: fieldIndex*: FieldId
  Record* = object
    field*: Field # absent at the root
    members*: seq[Member]
  Layout* = object
    ctor*: NifCursor                 # empty for a regular object
    wire*: string
    fields*: Pool[FieldId, Field]
    records*: Pool[RecordId, Record] # constructor tree, independent of wire slot order
    transparent*: bool
    choices*: Pool[ChoiceId, Choice]
    gates*: int
    namedOnly*: bool
  EnumMember* = object
    sym*: NifCursor
    name*, wire*: string
  SchemaMode* = enum
    PairedMode, WriteOnlyMode, ReadOnlyMode
  ViaCheck* = object
    wire*: NifCursor
    opts*: Options
    path*, rootName*: string
    checkPair*, publicBoundary*: bool
  Schema* = object
    model*: NifCursor
    rootSym*: SymId
    location*: LineInfo
    name*: string
    mode*: SchemaMode
    refs*: int
    opts*: Options
    layouts*: Pool[LayoutId, Layout]
    participant*: FieldId
    validators*: seq[Options]
    baseVia*: seq[Options]
    viaChecks*: seq[ViaCheck]

proc `=copy`(dest: var Layout; src: Layout) {.error.}
proc `=dup`(src: Layout): Layout {.error.}

proc `=copy`(dest: var Record; src: Record) {.error.}
proc `=dup`(src: Record): Record {.error.}
proc `=copy`(dest: var Choice; src: Choice) {.error.}
proc `=dup`(src: Choice): Choice {.error.}
proc `=copy`(dest: var Arm; src: Arm) {.error.}
proc `=dup`(src: Arm): Arm {.error.}
proc `=copy`(dest: var Schema; src: Schema) {.error.}
proc `=dup`(src: Schema): Schema {.error.}

func hasDefault*(opts: Options): bool = opts.missing.kind != Required
func untagged*(opts: Options): bool = opts.tagging.kind == InferTag
func tag*(opts: Options): string =
  case opts.tagging.kind
  of AdjacentTag: result = opts.tagging.tag
  of InternalTag: result = opts.tagging.internal
  of InferTag, ExternalTag: result = ""
func content*(opts: Options): string =
  if opts.tagging.kind == AdjacentTag: result = opts.tagging.content
  else: result = ""

proc formatLoc(info: LineInfo): string =
  let pos = info.lineCol
  let path = info.filePath
  let sep = max(path.rfind('/'), path.rfind('\\'))
  let base = if sep >= 0: path[sep + 1 .. ^1] else: path
  if base.len > 0: base & "(" & $pos.line & ", " & $(pos.col + 1) & ")"
  else: "(" & $pos.line & ", " & $(pos.col + 1) & ")"

proc bad*(n: NifCursor; msg: string) {.raises: SchemaError, noreturn.} =
  raise SchemaError(msg: "sersir: " & msg, where: n.info)

proc requestCodecTypes*(adapter: SymId; model: NifCursor): NifBuilder =
  ## Request both declarations in the first round, including the target of a ref.
  let root = if model.typeKind == RefT: model.firstChild else: model
  if root.kind == Symbol and root.symId != adapter:
    return needTypes([adapter, root.symId])
  result = needTypes(adapter)

proc spelling*(n: NifCursor): string {.raises: SchemaError.} =
  if n.kind in {Symbol, SymbolDef}: return n.symId.symBasename
  if n.kind == Ident: return n.identText
  if n.kind == TagLit and n.tagText in ["true", "false"]: return n.tagText
  if n.kind == TagLit and n.tagText == "quoted":
    let c = n.firstChild
    if c.kind == Ident: return c.identText
  bad(n, "expected an identifier")

func restyle(name: string; style: NameStyle): string =
  if style == Unchanged: return name
  let delimiter = case style
    of SnakeCase, UpperSnakeCase: "_"
    of CobolCase, KebabCase, TrainCase: "-"
    of PathCase: "/"
    of PlainCase: " "
    of CamelCase, PascalCase, Unchanged: ""
  result = ""
  var first = true
  for ch in name:
    if ch in {'_', '-'}:
      first = true
    else:
      let start = first or ch in {'A'..'Z'}
      if start and result.len != 0: result.add delimiter
      if style in {UpperSnakeCase, CobolCase} or
          (start and (style in {PascalCase, TrainCase} or
           (style == CamelCase and result.len != 0))):
        result.add toUpperAscii(ch)
      else: result.add toLowerAscii(ch)
      first = false

proc styleName(n: NifCursor): NameStyle {.raises: SchemaError.} =
  let name = spelling(n)
  for style in NameStyle:
    if style != Unchanged and $style == name: return style
  bad(n, "unknown name style " & name)

proc wireName(n: NifCursor; name: string): string {.raises: SchemaError.} =
  if n.kind == StrLit: return n.stringValue
  result = restyle(name, styleName(n))

func moduleId*(s: string): string = s[s.rfind('.') + 1 .. ^1]

proc annotation(p: NifCursor; origin: string): string =
  if p.kind == TagLit and p.tagText == "pragma" and p.firstChild.kind == Symbol:
    let sym = p.firstChild.symId
    if moduleId(sym.symText) == origin: return sym.symBasename
  result = ""

proc hasMarker*(decl: TypeDecl; origin, name: string): bool =
  for p in decl.pragmas.children:
    if annotation(p, origin) == name: return true
  result = false

proc marked*(decl: TypeDecl; origin, direction: string): bool =
  for p in decl.pragmas.children:
    if annotation(p, origin) in ["serde", direction]: return true
  result = false

proc hasOwnerMarker*(decl: TypeDecl; origin: string): bool =
  for p in decl.pragmas.children:
    if annotation(p, origin) in ["serde", "serialize", "deserialize"]: return true
  result = false

proc declaredMode*(decl: TypeDecl; origin: string): SchemaMode {.raises: SchemaError.} =
  let hasSerde = decl.hasMarker(origin, "serde")
  let hasWrite = decl.hasMarker(origin, "serialize")
  let hasRead = decl.hasMarker(origin, "deserialize")
  let count = ord(hasSerde) + ord(hasWrite) + ord(hasRead)
  if count > 1:
    bad(decl.pragmas, "conflicting mode markers on " & decl.sourceName &
        "; use one of {.serde.}, {.serialize.}, or {.deserialize.}")
  if hasWrite: result = WriteOnlyMode
  elif hasRead: result = ReadOnlyMode
  else: result = PairedMode

proc genericHead*(decl: TypeDecl): NifCursor =
  result = default(NifCursor)
  if decl.typevars.kind == TagLit and decl.typevars.tagText == "at": result = decl.typevars.firstChild

proc innerObject*(decl: TypeDecl): bool =
  # Nimony lowers `R = ref object` to `ref R.Obj`, copying the pragmas
  # onto that inner declaration. `R = ref T` has no such inner object.
  let name = if decl.genericHead.hasMore: decl.genericHead else: decl.name
  result = name.symId.symBasename.endsWith(".Obj")

proc markedRegistration*(decl: TypeDecl; refs: int; origin, direction: string): bool =
  # The marker belongs to the nominal type, not every reference to its
  # fields. Only `ref object` has a reference in the declaration itself.
  refs == ord(decl.innerObject) and decl.marked(origin, direction)

func displayName*(name: string): string =
  if name.endsWith(".Obj"): name[0 .. ^5] else: name

proc typeDisplayName*(decl: TypeDecl): string {.raises: SchemaError.} =
  let sym = if decl.genericHead.hasMore: decl.genericHead else: decl.name
  result = displayName(spelling(sym))

proc isExportedDecl*(decl: TypeDecl; defs: NifCursor): bool =
  if decl.exported.kind != DotToken: return true
  if decl.genericHead.hasMore:
    let head = findTypeDecl(defs, decl.genericHead.symId)
    if head.hasMore and head.asTypeDecl.exported.kind != DotToken:
      return true
  result = false

proc isStdOpt*(decl: TypeDecl): bool =
  if not decl.genericHead.hasMore: return false
  var t = createTree()
  t.bindSym "Opt"
  result = decl.genericHead.symId == snapshot(t).symId

proc isStdContainer*(decl: TypeDecl): bool =
  if not decl.genericHead.hasMore: return false
  let sym = decl.genericHead.symId
  var t = createTree()
  t.bindSym "seq"
  if sym == snapshot(t).symId: return true
  t = createTree()
  t.bindSym "Opt"
  if sym == snapshot(t).symId: return true
  t = createTree()
  t.bindSym "Table"
  result = sym == snapshot(t).symId

proc recordBase*(decl: TypeDecl): NifCursor =
  # Nimony can represent `object of Base` as `(object (ref Base.Obj) ...)`.
  # The ref belongs to the base, not to the derived type or a field of it.
  result = decl.body.firstChild
  if result.typeKind == RefT: result = result.firstChild

proc sourceModule*(decl: TypeDecl): string =
  # A specialization may be emitted in a client module. Use the symbol of
  # the generic declaration to identify the owner of the source fields.
  if decl.genericHead.hasMore:
    result = moduleId(decl.genericHead.symText)
  else:
    result = moduleId(decl.name.symText)

# Arity was checked above; keep indexing local to the validated span.
proc argument(args: openArray[NifCursor]; i: int; where: NifCursor): NifCursor {.raises: SchemaError.} =
  if i < 0 or i >= args.len: bad(where, "missing pragma argument")
  result = args[i]

proc options*(pragmas: NifCursor; name, origin: string; onType: bool; owner = "";
    mode = PairedMode; checkMode = false): Options {.raises: SchemaError.} =
  var tagName = ""
  var contentName = ""
  var infer = false
  var deny = false
  var report = default(NifCursor)
  let label = if onType: name else: owner & "." & name
  result = Options(origin: origin, label: label, ownerNode: pragmas)
  template invalid(where: NifCursor; message: string) = bad(where, message & " on " & label)
  var used: seq[string] = @[]
  var nodes: seq[NifCursor] = @[]
  var ownerMarker = ""
  for p in pragmas.children:
    let key = annotation(p, origin)
    if key == "": continue
    if key in ["serde", "serialize", "deserialize"]:
      if not onType: invalid(p, "expected a type annotation")
      if ownerMarker != "":
        if key == ownerMarker:
          invalid(p, "duplicate owner marker " & key)
        else:
          bad(p, "conflicting mode marker " & key & " on " & label &
              "; use one of {.serde.}, {.serialize.}, or {.deserialize.}")
      ownerMarker = key
      var arg = p.firstChild
      skip arg
      while arg.hasMore:
        nodes.add arg
        skip arg
    else: nodes.add p
  for p in nodes:
    var head = p
    var args: seq[NifCursor] = @[]
    if p.kind == TagLit:
      if p.tagText notin ["call", "kv", "pragma"]: invalid(p, "expected a pragma")
      head = p.firstChild
      var a = head
      skip a
      while a.hasMore:
        args.add a
        skip a
    if head.kind == Symbol and moduleId(head.symText) != origin:
      invalid(p, "unknown option " & spelling(head))
    let key = spelling(head)
    if key in ["serde", "serialize", "deserialize"]:
      if key == ownerMarker:
        invalid(p, "duplicate owner marker " & key)
      else:
        bad(p, "conflicting mode marker " & key & " on " & label &
            "; use one of {.serde.}, {.serialize.}, or {.deserialize.}")
    if key in used: invalid(p, "duplicate pragma " & key)
    used.add key
    let typeOnly = key in ["skipPrivate", "skipPrivateSerializing", "skipPrivateDeserializing",
                           "renameAll", "onUnknownKeys", "denyUnknownFields", "transparent", "flattenable",
                           "tag", "content"]
    let fieldOnly = key in ["flatten", "renamed", "renameSerialize", "renameDeserialize", "aliases",
                            "skipped", "included", "omitNone", "skipSerializing", "skipDeserializing",
                            "skipSerializeIf"]
    let shared = key in ["defaultValue", "defaultWith", "untagged", "validate", "with", "via"]
    if not (typeOnly or fieldOnly or shared):
      invalid(p, "unknown option " & key)
    if checkMode:
      case mode
      of PairedMode:
        if key == "skipSerializeIf":
          bad(p, "skipSerializeIf is not allowed in paired schema " & label &
              "; use {.serialize.} for a write-only model")
        if key in ["renameSerialize", "renameDeserialize"]:
          bad(p, key & " is not allowed in paired schema " & label &
              "; use renamed or aliases, or separate {.serialize.} / {.deserialize.} models")
        if key in ["skipSerializing", "skipDeserializing"]:
          bad(p, key & " is not allowed in paired schema " & label &
              "; use skipped, or separate {.serialize.} / {.deserialize.} models")
        if key in ["skipPrivateSerializing", "skipPrivateDeserializing"]:
          bad(p, key & " is not allowed in paired schema " & label &
              "; use skipPrivate, or separate {.serialize.} / {.deserialize.} models")
      of WriteOnlyMode:
        if key in ["renameDeserialize", "skipDeserializing", "skipPrivateDeserializing"]:
          bad(p, key & " is read-only and not allowed in write-only schema " & label)
      of ReadOnlyMode:
        if key in ["renameSerialize", "skipSerializing", "skipPrivateSerializing",
            "skipSerializeIf"]:
          bad(p, key & " is write-only and not allowed in read-only schema " & label)
    if not shared and typeOnly != onType: invalid(p, "misplaced pragma " & key)
    case key
    of "transparent", "flattenable", "flatten", "skipped", "included", "omitNone", "skipSerializing",
       "skipDeserializing", "untagged", "skipPrivate", "skipPrivateSerializing", "skipPrivateDeserializing",
       "denyUnknownFields":
      if args.len != 0: invalid(p, key & " takes no arguments")
    of "defaultValue":
      if args.len > 1: invalid(p, "defaultValue takes at most one argument")
    of "aliases":
      if args.len == 0: invalid(p, "aliases requires at least one name")
    else:
      if args.len != 1: invalid(p, key & " requires one argument")
    template arg(i: int): NifCursor = argument(args, i, p)
    case key
    of "validate": result.validator = arg(0)
    of "with": result.withCodec = arg(0)
    of "via": result.viaWire = arg(0)
    of "transparent": result.transparent = true
    of "flattenable": result.flattenable = true
    of "tag", "content":
      if arg(0).kind != StrLit or arg(0).stringValue == "": invalid(p, key & " requires a nonempty string literal")
      if key == "tag": tagName = arg(0).stringValue
      else: contentName = arg(0).stringValue
    of "flatten":
      result.flatten = true
    of "renameAll": result.style = styleName(arg(0))
    of "renamed", "renameSerialize", "renameDeserialize":
      let wire = wireName(arg(0), name)
      if key != "renameDeserialize":
        if result.renameWrite: invalid(p, "conflicting write names")
        result.renameWrite = true
        result.writeName = wire
      if key != "renameSerialize":
        if result.renameRead: invalid(p, "conflicting read names")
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
    of "included": result.included = true
    of "skipSerializing": result.noWrite = true
    of "skipDeserializing": result.noRead = true
    of "skipSerializeIf": result.predicate = arg(0)
    of "denyUnknownFields": deny = true
    of "onUnknownKeys": report = arg(0)
    of "defaultValue":
      if result.missing.kind == DefaultFactory: invalid(p, "defaultValue conflicts with defaultWith")
      if result.missing.kind == RestoreNone: invalid(p, "defaultValue conflicts with omitNone")
      if args.len == 1: result.missing = MissingPolicy(kind: ExplicitDefault, expression: arg(0))
      else: result.missing = MissingPolicy(kind: ImplicitDefault)
    of "defaultWith":
      if result.missing.kind in {ImplicitDefault, ExplicitDefault}:
        invalid(p, "defaultWith conflicts with defaultValue")
      if result.missing.kind == RestoreNone: invalid(p, "defaultWith conflicts with omitNone")
      result.missing = MissingPolicy(kind: DefaultFactory, factory: arg(0))
    of "omitNone":
      if result.missing.kind in {ImplicitDefault, ExplicitDefault, DefaultFactory}:
        invalid(p, "omitNone conflicts with defaultValue or defaultWith")
      result.missing = MissingPolicy(kind: RestoreNone)
    of "untagged":
      if not onType and nodes.len != 1: invalid(p, "untagged excludes other tag annotations")
      infer = true
    else: invalid(p, "unknown pragma " & key)
  if contentName != "":
    if tagName == "": invalid(pragmas, "content requires tag")
    if tagName == contentName: invalid(pragmas, "tag and content require distinct keys")
  if infer and tagName != "": invalid(pragmas, "untagged conflicts with tag")
  if result.withCodec.hasMore and result.viaWire.hasMore:
    invalid(pragmas, "conflicting node strategies: with cannot be combined with via")
  if result.withCodec.hasMore and (result.noRead or result.noWrite):
    invalid(pragmas, "with conflicts with skip annotations")
  if result.viaWire.hasMore and (result.noRead or result.noWrite):
    invalid(pragmas, "via conflicts with skip annotations")
  if onType and (result.withCodec.hasMore or result.viaWire.hasMore):
    if result.transparent:
      invalid(pragmas, "conflicting node strategies: transparent cannot be combined with with or via")
    if result.flattenable or deny or report.hasMore or result.style != Unchanged or
        result.privateRead or result.privateWrite or result.hasDefault or infer or tagName != "":
      invalid(pragmas, "whole-model with or via excludes record options")
  if result.transparent and (deny or report.hasMore or result.style != Unchanged):
    invalid(pragmas, "transparent has no keys; remove record naming and unknown-key options")
  if result.flattenable and result.transparent:
    invalid(pragmas, "flattenable conflicts with transparent")
  if result.flattenable and (deny or report.hasMore):
    invalid(pragmas, "flattenable cannot declare its own unknown-key policy")
  if result.flattenable and result.validator.hasMore:
    invalid(pragmas, "flattenable cannot declare a model validator")
  if result.flattenable and (tagName != "" or contentName != ""):
    invalid(pragmas, "flattenable supports only untagged native sums (remove tag/content)")
  if deny and report.hasMore:
    bad(pragmas, "conflicting annotations on " & name & ": denyUnknownFields cannot be combined with onUnknownKeys")
  if deny: result.extras = UnknownPolicy(kind: RejectExtras)
  elif report.hasMore: result.extras = UnknownPolicy(kind: ReportExtras, callback: report)
  if infer: result.tagging = TagLayout(kind: InferTag)
  elif contentName != "": result.tagging = TagLayout(kind: AdjacentTag, tag: tagName, content: contentName)
  elif tagName != "": result.tagging = TagLayout(kind: InternalTag, internal: tagName)
  if result.flatten and (nodes.len > 2 or (nodes.len == 2 and not result.included)):
    invalid(pragmas, "flatten excludes other field annotations")
  if result.missing.kind == RestoreNone and (result.noWrite or result.noRead or result.predicate.hasMore):
    invalid(pragmas, "omitNone conflicts with skip annotations")

proc checkAlias*(alias: TypeDecl; origin: string; isRef: bool) {.raises: SchemaError.} =
  let name = spelling(alias.name)
  for p in alias.pragmas.children:
    let key = annotation(p, origin)
    if key != "":
      let kind = if isRef: "ref alias " else: "alias "
      let hint = if isRef: " or use a ref object" else: ""
      bad(p, key & " on " & kind & name & "; annotate the target object" & hint)

proc fieldPragmas(body: NifCursor; name: NifCursor): NifCursor =
  result = default(NifCursor)
  # Nimony 0.6.5 can coalesce custom pragmas on a specialized field.
  # Recover only its annotations from the generic definition; the concrete
  # field symbol, visibility, type and branch still come from the instance.
  if body.otherKind in {FldU, GfldU}:
    let source = body.asLocal
    if source.name.kind == SymbolDef and source.name.info.lineCol == name.info.lineCol and
        source.name.symId.symBasename == name.symId.symBasename:
      return source.pragmas
  elif body.typeKind == ObjectT or body.stmtKind in {CaseS, WhenS, StmtsS} or
      body.otherKind in {OfU, ElifU, ElseU}:
    # `when` is gone from the instance. Search every source arm by
    # declaration location, not by evaluating the condition or name alone.
    for child in body.children:
      result = fieldPragmas(child, name)
      if result.hasMore: return

proc annotations(field: Local; generic: NifCursor): NifCursor =
  result = field.pragmas
  if generic.hasMore and result.kind != DotToken:
    let original = fieldPragmas(generic.asTypeDecl.body, field.name)
    if original.hasMore: result = original

proc flattened*(field: Local; generic: NifCursor; origin: string): bool =
  if field.pragmas.kind != DotToken:
    for p in field.annotations(generic).children:
      if annotation(p, origin) == "flatten": return true
  result = false

proc specialize(dest: var NifBuilder; n, parameters, arguments: NifCursor) =
  # Nimony preserves parameter symbols in field pragmas but can leave
  # identifiers in type pragmas. Only bind those in expression positions.
  let name = if n.exprKind == QuotedX: n.firstChild else: n
  if name.kind in {Symbol, Ident}:
    var arg = arguments
    for param in parameters.children:
      if not arg.hasMore: break
      let id = param.firstChild.symId
      if (name.kind == Symbol and name.symId == id) or
          (name.kind == Ident and name.identText == id.symBasename):
        dest.addSubtree arg
        return
      skip arg
  if n.kind != TagLit or n.exprKind == QuotedX:
    dest.addSubtree n
  else:
    dest.openTree(n.tagId, n.info)
    var first = true
    for child in n.children:
      if (first and n.tagText in ["kv", "vv"]) or (not first and n.exprKind == DotX):
        # Nimony also binds a matching label to the generic parameter in
        # the *original* pragma. A label denotes a spelling, not a value.
        if child.kind == Symbol: dest.addIdent child.symId.symBasename
        else: dest.addSubtree child
      else: dest.specialize(child, parameters, arguments)
      first = false
    dest.closeTree()

proc specialize*(opts: var Options; generic, instance: NifCursor) =
  if not generic.hasMore: return
  opts.ownerNode = generic.asTypeDecl.name
  let parameters = generic.asTypeDecl.typevars
  template substitute(expr: var NifCursor) =
    if expr.hasMore:
      var tree = createTree()
      tree.specialize(expr, parameters, instance)
      expr = snapshot(tree)
  if opts.missing.kind == ExplicitDefault: substitute(opts.missing.expression)
  elif opts.missing.kind == DefaultFactory: substitute(opts.missing.factory)
  if opts.extras.kind == ReportExtras: substitute(opts.extras.callback)
  substitute(opts.predicate)
  substitute(opts.withCodec)
  substitute(opts.viaWire)
  substitute(opts.validator)

type
  Part = object
    owner: Options
    body: NifCursor
  BoundaryKey* = tuple[sym: SymId; refs: int]
  Context = object
    declarations: NifCursor
    origin, direction, registration, boundaryPath: string
    mode: SchemaMode
    publicBoundary: bool

proc `=copy`(dest: var Context; src: Context) {.error.}
proc `=dup`(src: Context): Context {.error.}

proc declHasMarker(decl: TypeDecl; declarations: NifCursor; origin, name: string): bool =
  if decl.hasMarker(origin, name): return true
  if decl.genericHead.hasMore:
    let head = findTypeDecl(declarations, decl.genericHead.symId)
    if head.hasMore: return head.asTypeDecl.hasMarker(origin, name)
  result = false

proc parts(ctx: Context; hierarchy: seq[TypeDecl]; flattening = false;
           forcePaired = false; scope = RootRecord): seq[Part] {.raises: SchemaError.} =
  result = @[]
  for i in countdown(hierarchy.high, 0):
    let decl = hierarchy[i]
    let selfPaired = declHasMarker(decl, ctx.declarations, ctx.origin, "serde")
    var derivedPaired = ctx.mode == PairedMode or forcePaired
    if not derivedPaired:
      for j in 0 ..< i:
        if declHasMarker(hierarchy[j], ctx.declarations, ctx.origin, "serde"):
          derivedPaired = true
          break
    if i > 0 and not selfPaired:
      let hasWrite = declHasMarker(decl, ctx.declarations, ctx.origin, "serialize")
      let hasRead = declHasMarker(decl, ctx.declarations, ctx.origin, "deserialize")
      if hasWrite xor hasRead:
        let kind = if hasRead: "read-only" else: "write-only"
        if derivedPaired:
          bad(decl.pragmas, "paired schema cannot inherit from " & kind & " base " & decl.sourceName &
              "; mark " & decl.sourceName & " with {.serde.} or use a matching directional subtype")
        if (ctx.mode == ReadOnlyMode and hasWrite) or (ctx.mode == WriteOnlyMode and hasRead):
          bad(decl.pragmas, ctx.direction & " cannot inherit from " & kind & " base " & decl.sourceName)
    let partPaired = selfPaired or derivedPaired
    let partMode = if partPaired: PairedMode else: ctx.mode
    let owner = decl.sourceModule
    var opts = options(decl.pragmas, typeDisplayName(decl), ctx.origin, true, mode = partMode, checkMode = true)
    opts.paired = partPaired
    opts.pairedScope = scope
    opts.source = owner
    opts.ownerNode = decl.name
    opts.reading = ctx.direction == "deserialize"
    if decl.genericHead.hasMore:
      let head = findTypeDecl(ctx.declarations, decl.genericHead.symId)
      if head.hasMore:
        opts.generic = head
        var instance = decl.genericHead
        skip instance
        opts.instance = instance
        opts.specialize(head, instance)
    opts.depth = i
    # The registering module can see its own ancestors' private fields.
    # A standalone flattenable marker applies only to the actual flattened child.
    if owner == ctx.registration or selfPaired or declHasMarker(decl, ctx.declarations, ctx.origin, ctx.direction) or
        (flattening and i == 0 and opts.flattenable):
      opts.owner = owner
    result.add Part(owner: opts, body: decl.body)

proc isOptType(typ, declarations: NifCursor): bool =
  var cur = typ
  var seen: seq[SymId] = @[]
  while cur.kind == Symbol and cur.symId notin seen:
    seen.add cur.symId
    let node = findTypeDecl(declarations, cur.symId)
    if not node.hasMore: return false
    let decl = node.asTypeDecl
    if decl.isStdOpt: return true
    if decl.body.kind == Symbol:
      cur = decl.body
      continue
    return false
  result = false

proc refKind(typ, declarations: NifCursor): tuple[isRef, allowNil: bool] =
  result = (false, false)
  var cur = typ
  var seen: seq[SymId] = @[]
  while cur.kind == Symbol and cur.symId notin seen:
    seen.add cur.symId
    let node = findTypeDecl(declarations, cur.symId)
    if not node.hasMore: return
    cur = node.asTypeDecl.body
  if cur.typeKind == RefT:
    var modifier = cur.firstChild
    skip modifier
    result = (true, modifier.hasMore and modifier.exprKind == NilX)

proc addField(m: var Layout; ctx: Context; owner: Options; n: NifCursor; gate: GateId;
              role: FieldRole; parent = RootRecord) {.raises: SchemaError.}
proc addItem(m: var Layout; ctx: Context; owner: Options;
             n: NifCursor; gate: GateId; payload: bool; parent = RootRecord) {.raises: SchemaError.}
proc native(n: NifCursor): bool

proc sourceName*(decl: TypeDecl): string {.raises: SchemaError.} =
  result = spelling(decl.name)
  if decl.innerObject and result.endsWith(".Obj"):
    result = result[0 .. ^5]

proc storagePragma(pragmas: NifCursor): NifCursor =
  for p in pragmas.children:
    if p.pragmaKind in {UnionP, IncompleteStructP}: return p
  result = default(NifCursor)

proc badStorage*(decl: TypeDecl; declarations: NifCursor): NifCursor =
  result = storagePragma(decl.pragmas)
  if not result.hasMore and decl.genericHead.hasMore:
    let head = findTypeDecl(declarations, decl.genericHead.symId)
    if head.hasMore: result = storagePragma(head.asTypeDecl.pragmas)

proc enumMapping*(decl: TypeDecl): seq[EnumMember] {.raises: SchemaError.} =
  let typeName = decl.sourceName
  if decl.body.typeKind notin {EnumT, OnumT}:
    bad(decl.name, "cannot prove unambiguous default enum mapping for " & typeName &
        "; define an explicit enum codec")
  result = @[]
  var item = decl.body.firstChild
  if not item.hasMore:
    bad(decl.name, "cannot prove unambiguous default enum mapping for empty enum " & typeName &
        "; define an explicit enum codec")
  skip item # underlying integer base type
  while item.hasMore:
    if item.otherKind != EfldU:
      bad(item, "cannot prove unambiguous default enum mapping for " & typeName &
          "; define an explicit enum codec")
    let member = item.asLocal
    if member.name.kind != SymbolDef:
      bad(member.name, "cannot prove unambiguous default enum mapping for " & typeName &
          "; define an explicit enum codec")
    let memberName = member.name.symId.symBasename
    var wire = ""
    if member.val.exprKind == TupX:
      var part = member.val.firstChild
      skip part # ordinal value
      if part.kind != StrLit:
        bad(member.name, "cannot prove unambiguous default enum mapping for " & typeName & "." & memberName &
            "; define an explicit enum codec")
      wire = part.stringValue
    else:
      bad(member.name, "cannot prove unambiguous default enum mapping for " & typeName & "." & memberName &
          "; define an explicit enum codec")
    for prev in result:
      if prev.wire == wire:
        bad(member.name, "duplicate enum string representation \"" & wire & "\" on " & typeName &
            " (" & prev.name & ", " & memberName & "); define an explicit enum codec")
    result.add EnumMember(sym: member.name, name: memberName, wire: wire)
    skip item
  if result.len == 0:
    bad(decl.name, "cannot prove unambiguous default enum mapping for empty enum " & typeName &
        "; define an explicit enum codec")

proc requireRecord*(decl: TypeDecl; declarations: NifCursor; operation: string; via = "") {.raises: SchemaError.} =
  let p = decl.badStorage(declarations)
  if not p.hasMore: return
  let name = decl.sourceName
  let context = if via != "" and via != name: " via " & via else: ""
  if p.pragmaKind == UnionP:
    bad(p, operation & " cannot structurally traverse union " & name & context &
        "; write a manual whole-value projection (explicit serialize/deserialize or whole-model conversion)")
  bad(p, operation & " requires independent fields, not incomplete storage on " & name & context &
      "; write a manual whole-value projection")

proc inspectCases(parts: seq[Part]; label: string; transparent = false): NifCursor {.raises: SchemaError.} =
  # Direct and flattened records must agree on which sections can be inherited.
  result = default(NifCursor)
  var explicitCase = false
  for part in parts:
    if part.owner.depth > 0 and
        (part.owner.withCodec.hasMore or part.owner.transparent or part.owner.tagging.kind != ExternalTag):
      bad(part.owner.ownerNode, "cannot structurally inherit from base " & part.owner.label &
          " with a whole-model codec or layout; use a nested field or an explicit codec on " & label)
    var item = part.body.firstChild
    skip item
    while item.hasMore:
      if transparent and item.stmtKind == CaseS:
        bad(item, "transparent cannot be a variant: " & label)
      if native(item):
        if part.owner.depth > 0:
          bad(item, "cannot structurally inherit from native sum base " & part.owner.label & "; use a nested field")
        if result.hasMore: bad(item, "multiple native sum sections")
        if explicitCase: bad(item, "put the native sum before explicit case sections on " & label)
        result = item
      elif item.stmtKind == CaseS: explicitCase = true
      skip item

proc expandRecord(m: var Layout; ctx: Context; field: sink Field) {.raises: SchemaError.} =
  # The container has no key. Its leaves share the enclosing layout's
  # slots, gate and collision domain, not its naming or default policy.
  let label = field.opts.label
  let loc = field.decl.name
  var arg = field.decl.typ
  var hierarchy: seq[TypeDecl] = @[]
  var seen: seq[SymId] = @[]
  while arg.kind != DotToken:
    if arg.kind != Symbol: bad(loc, "flatten requires a value record on " & label)
    if arg.symId in seen: bad(loc, "cyclic flatten on " & label)
    seen.add arg.symId
    let node = findTypeDecl(ctx.declarations, arg.symId)
    if not node.hasMore: bad(loc, "flatten requires a concrete record on " & label)
    let decl = node.asTypeDecl
    if decl.body.kind == Symbol:
      decl.checkAlias(ctx.origin, false)
      arg = decl.body
      continue
    if decl.body.typeKind != ObjectT: bad(loc, "flatten requires a value record on " & label)
    decl.requireRecord(ctx.declarations, "flatten", label)
    hierarchy.add decl
    arg = decl.recordBase
  var ancestor = field.parent
  while ancestor != RootRecord:
    template container: Field = m.records[ancestor].field
    if container.decl.typ.symId == field.decl.typ.symId: bad(loc, "cyclic flatten on " & label)
    ancestor = container.parent
  let parent = m.records.nextId
  m.records[field.parent].members.add NestedRecord(recordIndex: parent)
  let gate = field.gate
  let fieldTyp = field.decl.typ
  let ownerPaired = field.opts.paired
  let childScope = if ownerPaired: field.opts.pairedScope else: parent
  m.records.add Record(field: ensureMove(field))
  let parts = ctx.parts(hierarchy, flattening = true, forcePaired = ownerPaired, scope = childScope)
  if parts.len == 0: bad(loc, "empty flatten hierarchy")
  if isOptType(fieldTyp, ctx.declarations):
    bad(loc, "cannot flatten an optional or variant record on " & label)
  template child: Options = parts[parts.len-1].owner
  for part in parts:
    if part.owner.validator.hasMore: bad(loc, "cannot flatten a validated model on " & label)
    if part.owner.extras.kind != IgnoreExtras:
      bad(loc, "cannot flatten a model with its own unknown-key policy on " & label)
    if part.owner.withCodec.hasMore or part.owner.viaWire.hasMore:
      bad(loc, "cannot flatten a converted or custom-codec model on " & label)
    if part.owner.transparent: bad(loc, "cannot flatten a transparent wrapper on " & label)
  let hasNativeSum = inspectCases(parts, label).hasMore
  if not hasNativeSum:
    for part in parts:
      if part.owner.tagging.kind != ExternalTag:
        bad(loc, "sum layout requires a native sum on " & part.owner.label)
  if hasNativeSum and child.tagging.kind != InferTag:
    let childName = if hierarchy.len > 0: hierarchy[0].sourceName else: label
    let style =
      case child.tagging.kind
      of InternalTag: "internally tagged"
      of AdjacentTag: "adjacently tagged"
      of ExternalTag, InferTag: "externally tagged"
    bad(loc, "cannot flatten " & style & " native sum " & childName & " at " & label &
        "; Sersir 1.0 supports flattening only untagged native sums (use an ordinary nested field instead)")
  if hierarchy.len > 0:
    let childDecl = hierarchy[0]
    let hasSerde = declHasMarker(childDecl, ctx.declarations, ctx.origin, "serde")
    let hasWrite = declHasMarker(childDecl, ctx.declarations, ctx.origin, "serialize")
    let hasRead = declHasMarker(childDecl, ctx.declarations, ctx.origin, "deserialize")
    if not hasSerde and (hasWrite xor hasRead):
      let kind = if hasRead: "read-only" else: "write-only"
      let childName = childDecl.sourceName
      if ctx.mode == PairedMode or ownerPaired:
        bad(loc, "paired schema cannot flatten " & kind & " model " & childName & " at " & label &
            "; mark " & childName & " with {.serde.} or use a directional parent")
      if (ctx.mode == ReadOnlyMode and hasWrite) or (ctx.mode == WriteOnlyMode and hasRead):
        bad(loc, "cannot flatten " & kind & " model " & childName & " at " & label)
  if hierarchy.len > 0 and not child.flattenable:
    let childName = hierarchy[0].sourceName
    bad(loc, "cannot flatten " & childName & " at " & label &
        "; mark " & childName & " with flattenable")
  for part in parts:
    var item = part.body.firstChild
    skip item
    while item.hasMore:
      if native(item):
        m.addCase(ctx, part.owner, item, gate, native = true, parent = parent)
      else:
        m.addItem(ctx, part.owner, item, gate, false, parent = parent)
      skip item

proc addField(m: var Layout; ctx: Context; owner: Options; n: NifCursor; gate: GateId;
              role: FieldRole; parent = RootRecord) {.raises: SchemaError.} =
  let discriminator = role == Discriminator
  if n.otherKind notin {FldU, GfldU}: bad(n, "expected a field")
  let decl = n.asLocal
  let name = spelling(decl.name)
  let prefix = if parent == RootRecord: owner.label else: m.records[parent].field.opts.label
  let fieldMode = if owner.paired: PairedMode else: ctx.mode
  var o = options(decl.annotations(owner.generic), name, owner.origin, false, prefix, mode = fieldMode,
      checkMode = true)
  o.paired = owner.paired
  o.pairedScope = owner.pairedScope
  o.specialize(owner.generic, owner.instance)
  o.source = owner.source
  o.ownerNode = if owner.ownerNode.hasMore: owner.ownerNode else: decl.name
  if o.included and decl.exported.kind != DotToken:
    bad(n, "included applies only to private fields on " & o.label)
  if o.included and (o.noWrite or o.noRead or owner.privateWrite or owner.privateRead):
    bad(n, "included cannot be combined with skipPrivate or skip annotations on " & o.label)
  if decl.exported.kind == DotToken:
    o.owner = owner.owner
    o.noWrite = o.noWrite or owner.privateWrite
    o.noRead = o.noRead or owner.privateRead
    # Check the owner privacy policy independently of field access.
    if ctx.publicBoundary:
      let excludedHere = if owner.reading: o.noRead else: o.noWrite
      if not o.included and not excludedHere and not o.untagged:
        let via = if ctx.boundaryPath != "": " (reached via " & ctx.boundaryPath & ")" else: ""
        let ownerNote = if parent != RootRecord: " (owner " & owner.label & ")" else: ""
        bad(n, "private field " & o.label & ownerNote & " on public boundary" & via &
            " requires an explicit owner policy (mark field with included or skipped, or mark " &
            owner.label & " with skipPrivate)")
    # Reading constructs even excluded fields. Writing only touches emitted
    # fields and selectors (including an untagged selector used for dispatch).
    if o.owner == "" and (owner.reading or discriminator or not o.noWrite):
      if parent != RootRecord:
        bad(m.records[parent].field.decl.name, "cannot flatten private field " & o.label &
            "; use an accessible value record, not opaque storage")
      bad(n, "private field " & o.label & "; declare serialization on the owner type or export the field")
  o.depth = owner.depth
  if (o.viaWire.hasMore or o.withCodec.hasMore) and (o.noRead or o.noWrite):
    bad(n, "with or via on excluded field " & o.label)
  if o.validator.hasMore and o.noRead and o.noWrite:
    bad(n, "validate on excluded field " & o.label)
  if o.flatten and (discriminator or o.noRead or o.noWrite):
    bad(n, "flatten requires a visible, non-discriminator field: " & o.label)
  if o.untagged:
    if not discriminator: bad(n, "untagged requires a discriminator: " & o.label)
    o.noWrite = true
    o.noRead = true
  if discriminator and not o.untagged and (o.noWrite or o.noRead or o.predicate.hasMore):
    bad(n, "cannot skip a discriminator; use untagged on " & o.label)
  if m.transparent:
    if o.flatten or o.renameWrite or o.renameRead or o.aliases.len != 0 or o.predicate.hasMore or
        o.missing.kind == RestoreNone:
      bad(n, "transparent has no field keys; remove flatten, renaming, aliases, omitNone or skipSerializeIf on " & o.label)
    if o.hasDefault and not o.noRead:
      bad(n, "transparent input is never missing; defaultValue requires an excluded field on " & o.label)
  if o.missing.kind == RestoreNone:
    if discriminator: bad(n, "omitNone cannot be used on a discriminator on " & o.label)
    if not isOptType(decl.typ, ctx.declarations):
      bad(n, "omitNone requires an Opt[T] field on " & o.label)
  if not o.hasDefault and not discriminator and not o.flatten:
    o.missing = owner.missing
  let normal = restyle(name, owner.style)
  let output = if o.renameWrite: o.writeName else: normal
  let canonical = if o.renameRead: o.readName else: normal
  var inputs: seq[string] = @[canonical]
  for a in o.aliases:
    if a notin inputs: inputs.add a
  if not o.flatten and not m.transparent:
    if fieldMode == PairedMode:
      if o.noWrite != o.noRead:
        bad(n, "paired schema requires matching read/write participation on " & o.label)
      if not o.noWrite and output notin inputs:
        bad(n, "paired schema output key \"" & output & "\" on " & o.label &
            " is not accepted on read; use directional models for asymmetric keys")
    for other in m.fields:
      template conflict: string =
        " (first field: " & other.opts.label & "; conflicting field: " & o.label & ") [" &
        formatLoc(other.decl.name.info) & " vs " & formatLoc(decl.name.info) & "]"
      let samePaired = o.paired and other.opts.paired and o.pairedScope == other.opts.pairedScope
      if (ctx.mode != ReadOnlyMode or samePaired) and not other.opts.noWrite and not o.noWrite and
          output == other.output:
        bad(n, "duplicate write name: " & output & conflict)
      if ctx.mode != WriteOnlyMode or samePaired:
        for key in inputs:
          if key in other.inputs: bad(n, "duplicate read name: " & key & conflict)
  let flatten = o.flatten
  let named = o.noRead != o.noWrite or o.predicate.hasMore or o.missing.kind == RestoreNone
  let reference = refKind(decl.typ, ctx.declarations)
  if fieldMode != WriteOnlyMode and reference.isRef and not reference.allowNil and
      (o.missing.kind == ImplicitDefault or (o.noRead and o.missing.kind == Required)):
    bad(n, "cannot implicitly default non-nil reference " & o.label & "; use defaultWith(make)")
  let field = Field(name: name, decl: decl, opts: o, inputs: inputs, output: output,
    gate: gate, role: role, parent: parent, isRef: reference.isRef, allowNil: reference.allowNil)
  if flatten:
    m.expandRecord(ctx, ensureMove(field))
    return
  if named: m.namedOnly = true
  m.records[parent].members.add LeafField(fieldIndex: m.fields.nextId)
  m.fields.add ensureMove(field)

proc ident(name: string): NifCursor =
  var t = createTree()
  t.addIdent name
  result = snapshot(t)

proc symbol(n: NifCursor): NifCursor =
  var t = createTree()
  t.addSymUse n.symId, n.info
  result = snapshot(t)

proc selectorValues(tag, declarations: NifCursor): seq[NifCursor] =
  result = @[]
  if tag.typeKind == BoolT:
    result = @[ident("false"), ident("true")]
  elif tag.kind == Symbol:
    let node = findTypeDecl(declarations, tag.symId)
    if node.hasMore and node.asTypeDecl.body.typeKind in {EnumT, OnumT}:
      for item in node.asTypeDecl.body.children:
        if item.tagText == "efld": result.add symbol(item.asLocal.name)

proc addRange(arm: var Arm; span, tag, declarations: NifCursor; label: string) {.raises: SchemaError.} =
  # Both constructor generation and costing need one concrete selector per value.
  proc matches(value, bound: NifCursor): bool =
    if value.kind == Symbol: return bound.kind == Symbol and value.symId == bound.symId
    result = bound.kind == TagLit and value.identText == bound.tagText
  let first = span.firstChild
  var last = first
  skip last
  var inside = false
  for value in selectorValues(tag, declarations):
    if matches(value, first): inside = true
    if inside:
      arm.labels.add value
      if matches(value, last): return
  bad(span, "case range requires bool literals or enum members on " & label & "; list the labels explicitly")

proc remaining(tag, declarations: NifCursor; arms: seq[Arm]): seq[NifCursor] {.raises: SchemaError.} =
  let names = selectorValues(tag, declarations)
  if names.len == 0: return @[]
  var used: seq[string] = @[]
  for arm in arms:
    for label in arm.labels: used.add spelling(label)
  result = @[]
  for name in names:
    if spelling(name) notin used: result.add name

proc isUntaggedSelector(typ, declarations: NifCursor): bool =
  var cur = typ
  var seen: seq[SymId] = @[]
  while cur.kind == Symbol:
    if cur.symId in seen: return false
    seen.add cur.symId
    let decl = findTypeDecl(declarations, cur.symId)
    if not decl.hasMore: return false
    let body = decl.asTypeDecl.body
    if body.typeKind == EnumT: return true
    if body.kind == Symbol: cur = body
    else: return false
  result = cur.typeKind == BoolT

proc addCase(m: var Layout; ctx: Context; owner: Options;
             n: NifCursor; gate: GateId; native = false; parent = RootRecord) {.raises: SchemaError.} =
  var part = n.firstChild
  if part.otherKind != FldU or part.asLocal.name.kind == DotToken:
    bad(n, "native sum case must be at object level")
  let idx = m.choices.nextId
  let tag = m.fields.nextId
  if native:
    m.choices.add Choice(owner: parent, parentGate: gate, native: true)
  else:
    m.addField(ctx, owner, part, gate, Discriminator, parent = parent)
    m.choices.add Choice(owner: parent, parentGate: gate, native: false, tag: tag)
  let inferred = native or m.fields[tag].opts.untagged
  let label = if native: owner.label else: m.fields[tag].opts.label
  if not native and m.fields[tag].opts.untagged:
    if not isUntaggedSelector(m.fields[tag].decl.typ, ctx.declarations):
      bad(n, "untagged selector must be bool or ordinal enum on " & label)
  if inferred: m.namedOnly = true
  var emptyCount = 0
  skip part
  while part.hasMore:
    var body = part.firstChild
    inc m.gates
    var arm = Arm(id: GateId(m.gates))
    if part.tagText == "of":
      for value in body.children:
        if not native and value.kind == TagLit and value.tagText == "range":
          arm.addRange(value, m.fields[tag].decl.typ, ctx.declarations, label)
        else:
          arm.labels.add value
      skip body
    else:
      if native: bad(part, "expected a sum constructor")
      arm.labels = remaining(m.fields[tag].decl.typ, ctx.declarations, m.choices[idx].arms)
      if arm.labels.len == 0: bad(part, "else needs a bool or enum selector on " & label)
    if inferred and arm.labels.len != 1: bad(part, "untagged needs one selector per branch on " & label)
    let first = m.fields.len
    let firstRecord = m.records.len
    m.addItem(ctx, owner, body, arm.id, native, parent = parent)
    if inferred:
      var anchored = false
      arm.empty = m.fields.len == first and m.records.len == firstRecord
      for i in first ..< m.fields.len:
        template f: Field = m.fields[FieldId(i)]
        if f.gate == arm.id and not f.opts.noRead and not f.opts.noWrite and
            not f.opts.predicate.hasMore and f.opts.missing.kind == Required and
            ((ctx.mode != PairedMode and not f.opts.paired) or f.output in f.inputs):
          anchored = true
      if not arm.empty and not anchored: bad(part, "untagged branch needs a stable visible key on " & label)
      if arm.empty: inc emptyCount
    m.choices[idx].arms.add arm
    skip part
  if emptyCount > 1: bad(n, "untagged has multiple empty branches on " & label)

proc addItem(m: var Layout; ctx: Context; owner: Options;
             n: NifCursor; gate: GateId; payload: bool; parent = RootRecord) {.raises: SchemaError.} =
  if n.otherKind in {FldU, GfldU}:
    m.addField(ctx, owner, n, gate, (if payload: Payload else: Ordinary), parent = parent)
  elif n.stmtKind == StmtsS:
    for item in n.children: m.addItem(ctx, owner, item, gate, payload, parent = parent)
  elif n.stmtKind == CaseS and not payload: m.addCase(ctx, owner, n, gate, parent = parent)
  elif n.kind != TagLit or n.tagText != "nil": bad(n, "expected a field or case")

proc native(n: NifCursor): bool =
  result = n.stmtKind == CaseS and n.firstChild.asLocal.name.symId.symBasename == "`kind"

proc layout(parts: seq[Part]; ctx: Context; ctor, payload: NifCursor): Layout {.raises: SchemaError.} =
  if parts.len == 0: bad(ctor, "empty model layout")
  result = Layout(ctor: ctor, transparent: parts[parts.len-1].owner.transparent)
  result.records.add Record()
  for part in parts:
    var item = part.body.firstChild
    skip item
    while item.hasMore:
      if native(item):
        if parts[parts.len-1].owner.untagged:
          result.addCase(ctx, part.owner, item, Shared, true)
        else:
          result.wire = restyle(spelling(ctor), part.owner.style)
          result.addItem(ctx, part.owner, payload, Shared, true)
      else: result.addItem(ctx, part.owner, item, Shared, false)
      skip item

proc checkConverted(body: NifCursor; opts: Options) {.raises: SchemaError.} =
  # A whole-model conversion never visits fields. Do not silently drop their policy.
  if body.otherKind in {FldU, GfldU}:
    let field = body.asLocal
    if field.pragmas.kind != DotToken:
      for p in field.annotations(opts.generic).children:
        if annotation(p, opts.origin) != "":
          bad(p, "model conversions exclude field annotations on " & opts.label)
  elif body.typeKind == ObjectT or body.stmtKind in {CaseS, StmtsS} or body.otherKind in {OfU, ElseU}:
    for child in body.children: checkConverted(child, opts)

proc buildRecordSpec*(shape: Layout; r: RecordId): RecordSpec =
  let rGate = if r == RootRecord: Shared else: shape.records[r].field.gate
  var specs: seq[ChoiceSpec] = @[]
  for choice in shape.choices:
    if choice.owner != r: continue
    let pGate = if choice.parentGate == rGate: 0 else: int(choice.parentGate)
    var armGates: seq[int] = @[]
    var armLabels: seq[int] = @[]
    for arm in choice.arms:
      armGates.add int(arm.id)
      armLabels.add(if choice.native: 1 else: arm.labels.len)
    specs.add ChoiceSpec(parentGate: pGate, armGates: armGates, armLabels: armLabels)
  var children: seq[RecordSpec] = @[]
  for member in shape.records[r].members:
    case member
    of NestedRecord(childId):
      children.add buildRecordSpec(shape, childId)
    of LeafField(_): discard
  let name = if r == RootRecord: "Row" else: shape.records[r].field.name
  RecordSpec(name: name, choices: specs, children: children)
proc analyzeImpl(model, declarations: NifCursor; hierarchy: seq[TypeDecl];
                 origin, direction, site: string; mode: SchemaMode; publicBoundary: bool; boundaryPath: string;
                 rootRefs: int; visited: var seq[BoundaryKey]; visitedNames: var seq[string];
                 viaChecks: var seq[ViaCheck]): Schema {.raises: SchemaError.}

proc walkBoundaryType(typ: NifCursor; ctx: Context; path: string; visited: var seq[BoundaryKey];
    visitedNames: var seq[string]; viaChecks: var seq[ViaCheck]) {.raises: SchemaError.} =
  if typ.typeKind == ArrayT:
    walkBoundaryType(typ.firstChild, ctx, path, visited, visitedNames, viaChecks)
    return
  if typ.typeKind == TupleT:
    for child in typ.children:
      if child.otherKind in {FldU, GfldU}:
        walkBoundaryType(child.asLocal.typ, ctx, path, visited, visitedNames, viaChecks)
      elif child.kind == TagLit and child.tagText == "kv":
        var v = child.firstChild
        skip v
        if v.hasMore: walkBoundaryType(v, ctx, path, visited, visitedNames, viaChecks)
      else:
        walkBoundaryType(child, ctx, path, visited, visitedNames, viaChecks)
    return
  var arg = typ
  var refs = 0
  var seenAliases: seq[SymId] = @[]
  while arg.kind != DotToken:
    if arg.typeKind == RefT:
      inc refs
      arg = arg.firstChild
      continue
    if arg.kind != Symbol: return
    if arg.symId in seenAliases: return
    seenAliases.add arg.symId
    let node = findTypeDecl(ctx.declarations, arg.symId)
    if not node.hasMore: return
    let decl = node.asTypeDecl
    if decl.body.kind == Symbol or decl.body.typeKind == RefT:
      let isRefObj = decl.body.typeKind == RefT and
        decl.body.firstChild.kind == Symbol and
        decl.body.firstChild.symId.symBasename == decl.name.symId.symBasename & ".Obj"
      if not isRefObj:
        decl.checkAlias(ctx.origin, decl.body.typeKind == RefT)
      arg = decl.body
      continue
    if decl.body.typeKind in {ArrayT, TupleT}:
      decl.checkAlias(ctx.origin, false)
      walkBoundaryType(decl.body, ctx, path, visited, visitedNames, viaChecks)
      return
    if decl.isStdContainer:
      var elem = decl.genericHead
      skip elem
      while elem.hasMore:
        walkBoundaryType(elem, ctx, path, visited, visitedNames, viaChecks)
        skip elem
      return
    if decl.body.typeKind != ObjectT: return
    if not decl.markedRegistration(refs, ctx.origin, ctx.direction): return
    let key: BoundaryKey = (sym: decl.name.symId, refs: refs)
    let nameKey = $refs & ":" & decl.name.symId.symText
    if key in visited or nameKey in visitedNames: return
    visited.add key
    visitedNames.add nameKey
    var childHierarchy: seq[TypeDecl] = @[decl]
    var baseArg = decl.recordBase
    var seenBases: seq[SymId] = @[decl.name.symId]
    while baseArg.kind != DotToken:
      if baseArg.typeKind == RefT: baseArg = baseArg.firstChild
      if baseArg.kind != Symbol or baseArg.symId in seenBases: break
      seenBases.add baseArg.symId
      let baseNode = findTypeDecl(ctx.declarations, baseArg.symId)
      if not baseNode.hasMore: break
      let baseDecl = baseNode.asTypeDecl
      if baseDecl.body.kind == Symbol or baseDecl.body.typeKind == RefT:
        baseArg = baseDecl.body
        continue
      if baseDecl.body.typeKind != ObjectT: break
      childHierarchy.add baseDecl
      baseArg = baseDecl.recordBase
    let childMode = decl.declaredMode(ctx.origin)
    discard analyzeImpl(typ, ctx.declarations, childHierarchy, ctx.origin, ctx.direction, "", childMode, true, path,
        refs, visited, visitedNames, viaChecks)
    return

proc checkBoundaryType*(typ, declarations: NifCursor; origin, direction, path: string;
    visitedNames: var seq[string]; viaChecks: var seq[ViaCheck]) {.raises: SchemaError.} =
  let ctx = Context(declarations: declarations, origin: origin, direction: direction, registration: "",
    mode: PairedMode, publicBoundary: true, boundaryPath: path)
  var visited: seq[BoundaryKey] = @[]
  walkBoundaryType(typ, ctx, path, visited, visitedNames, viaChecks)

proc checkPublicBoundary(schema: Schema; ctx: Context; visited: var seq[BoundaryKey];
    visitedNames: var seq[string]; viaChecks: var seq[ViaCheck]) {.raises: SchemaError.} =
  for shape in schema.layouts:
    for f in shape.fields:
      if ctx.direction == "deserialize":
        if f.opts.noRead or f.opts.viaWire.hasMore or f.opts.withCodec.hasMore: continue
      else:
        if f.opts.noWrite or f.opts.viaWire.hasMore or f.opts.withCodec.hasMore: continue
      let nextPath = if ctx.boundaryPath == "": f.opts.label else: ctx.boundaryPath & " -> " & f.opts.label
      walkBoundaryType(f.decl.typ, ctx, nextPath, visited, visitedNames, viaChecks)

proc checkFieldAliases*(typ, declarations: NifCursor; origin: string; seen: var seq[SymId]) {.raises: SchemaError.} =
  if typ.typeKind == RefT:
    checkFieldAliases(typ.firstChild, declarations, origin, seen)
    return
  if typ.typeKind == ArrayT:
    for child in typ.children: checkFieldAliases(child, declarations, origin, seen)
    return
  if typ.typeKind == TupleT:
    for child in typ.children:
      if child.otherKind in {FldU, GfldU}:
        checkFieldAliases(child.asLocal.typ, declarations, origin, seen)
      elif child.kind == TagLit and child.tagText == "kv":
        var v = child.firstChild
        skip v
        if v.hasMore: checkFieldAliases(v, declarations, origin, seen)
      else:
        checkFieldAliases(child, declarations, origin, seen)
    return
  if typ.kind != Symbol or typ.symId in seen: return
  seen.add typ.symId
  let node = findTypeDecl(declarations, typ.symId)
  if not node.hasMore: return
  let decl = node.asTypeDecl
  if decl.body.kind == Symbol or decl.body.typeKind == RefT:
    var targetSym = decl.body
    if targetSym.typeKind == RefT:
      targetSym = targetSym.firstChild
      if targetSym.typeKind == AtT: targetSym = targetSym.firstChild
    let isRefObj = decl.body.typeKind == RefT and targetSym.kind == Symbol and
      targetSym.symId.symBasename == decl.name.symId.symBasename & ".Obj"
    if not isRefObj:
      decl.checkAlias(origin, decl.body.typeKind == RefT)
      if decl.genericHead.hasMore:
        let head = findTypeDecl(declarations, decl.genericHead.symId)
        if head.hasMore: head.asTypeDecl.checkAlias(origin, decl.body.typeKind == RefT)
    checkFieldAliases(decl.body, declarations, origin, seen)
    return
  if decl.body.typeKind in {ArrayT, TupleT}:
    decl.checkAlias(origin, false)
    if decl.genericHead.hasMore:
      let head = findTypeDecl(declarations, decl.genericHead.symId)
      if head.hasMore: head.asTypeDecl.checkAlias(origin, false)
    checkFieldAliases(decl.body, declarations, origin, seen)
    return
  if decl.isStdContainer:
    var arg = decl.genericHead
    skip arg
    while arg.hasMore:
      checkFieldAliases(arg, declarations, origin, seen)
      skip arg

proc checkNestedPair*(typ, loc, declarations: NifCursor; origin, rootName, fieldLabel: string;
    seen: var seq[SymId]) {.raises: SchemaError.} =
  if typ.typeKind == RefT:
    checkNestedPair(typ.firstChild, loc, declarations, origin, rootName, fieldLabel, seen)
    return
  if typ.typeKind == ArrayT:
    for child in typ.children: checkNestedPair(child, loc, declarations, origin, rootName, fieldLabel, seen)
    return
  if typ.typeKind == TupleT:
    for child in typ.children:
      if child.otherKind in {FldU, GfldU}:
        checkNestedPair(child.asLocal.typ, loc, declarations, origin, rootName, fieldLabel, seen)
      elif child.kind == TagLit and child.tagText == "kv":
        var v = child.firstChild
        skip v
        if v.hasMore: checkNestedPair(v, loc, declarations, origin, rootName, fieldLabel, seen)
      else:
        checkNestedPair(child, loc, declarations, origin, rootName, fieldLabel, seen)
    return
  if typ.kind != Symbol or typ.symId in seen: return
  seen.add typ.symId
  let node = findTypeDecl(declarations, typ.symId)
  if not node.hasMore: return
  let decl = node.asTypeDecl
  var hasSerde = decl.hasMarker(origin, "serde")
  var hasWrite = decl.hasMarker(origin, "serialize")
  var hasRead = decl.hasMarker(origin, "deserialize")
  if decl.genericHead.hasMore:
    let headNode = findTypeDecl(declarations, decl.genericHead.symId)
    if headNode.hasMore:
      let headDecl = headNode.asTypeDecl
      hasSerde = hasSerde or headDecl.hasMarker(origin, "serde")
      hasWrite = hasWrite or headDecl.hasMarker(origin, "serialize")
      hasRead = hasRead or headDecl.hasMarker(origin, "deserialize")
    if decl.isStdContainer:
      var arg = decl.genericHead
      skip arg
      while arg.hasMore:
        checkNestedPair(arg, loc, declarations, origin, rootName, fieldLabel, seen)
        skip arg
      return
  if hasWrite and hasRead:
    bad(loc, "conflicting direction markers on " & decl.sourceName)
  if not hasSerde and (hasWrite xor hasRead):
    let kind = if hasRead: "read-only" else: "write-only"
    let childName = decl.sourceName
    bad(loc, "paired schema " & rootName & " cannot structurally include " & kind & " model " & childName &
        " at " & fieldLabel & "; mark " & childName &
        " with {.serde.}, use a directional parent, or use an explicit field codec")
  if decl.body.kind == Symbol or decl.body.typeKind in {RefT, ArrayT, TupleT}:
    checkNestedPair(decl.body, loc, declarations, origin, rootName, fieldLabel, seen)

proc analyzeImpl(model, declarations: NifCursor; hierarchy: seq[TypeDecl];
                 origin, direction, site: string; mode: SchemaMode; publicBoundary: bool; boundaryPath: string;
                 rootRefs: int; visited: var seq[BoundaryKey]; visitedNames: var seq[string];
                 viaChecks: var seq[ViaCheck]): Schema {.raises: SchemaError.} =
  # The compiler already instantiated each base, including constrained and
  # static parameters. Visit the base first to preserve positional order.
  if hierarchy.len == 0: bad(model, "empty model hierarchy")
  let registration = if site == "": hierarchy[0].sourceModule else: site
  result = Schema(model: model, rootSym: hierarchy[0].name.symId, location: hierarchy[0].name.info,
      name: typeDisplayName(hierarchy[0]), mode: mode, refs: rootRefs)
  let ctx = Context(declarations: declarations, origin: origin, direction: direction, registration: registration,
    mode: mode, publicBoundary: publicBoundary, boundaryPath: boundaryPath)
  let parts = ctx.parts(hierarchy)
  if parts.len == 0: bad(model, "empty model layout")
  result.opts = parts[parts.len-1].owner
  let customSum = result.opts.tagging.kind != ExternalTag
  for part in parts:
    if part.owner.validator.hasMore: result.validators.add part.owner
  if result.opts.withCodec.hasMore or result.opts.viaWire.hasMore:
    for part in parts: checkConverted(part.body, part.owner)
    if result.opts.viaWire.hasMore:
      let needPair = mode == PairedMode
      if needPair or publicBoundary:
        let nextPath = if boundaryPath == "": result.opts.label else: boundaryPath & " -> " & result.opts.label
        viaChecks.add ViaCheck(
          wire: result.opts.viaWire,
          opts: result.opts,
          path: nextPath,
          rootName: hierarchy[0].sourceName,
          checkPair: needPair,
          publicBoundary: publicBoundary
        )
    return
  let rootName = hierarchy[0].sourceName
  let modelName = if model.kind == Symbol: spelling(model) else: rootName
  for decl in hierarchy:
    let via = if decl.name.symId == hierarchy[0].name.symId: modelName else: rootName
    decl.requireRecord(declarations, direction, via)
  for part in parts:
    if part.owner.depth > 0 and part.owner.viaWire.hasMore:
      result.baseVia.add part.owner
  let sum = inspectCases(parts, result.name, result.opts.transparent)
  if not sum.hasMore and customSum:
    bad(hierarchy[0].name, "sum layout requires a native sum on " & result.name)
  if not sum.hasMore or result.opts.untagged:
    result.layouts.add layout(parts, ctx, default(NifCursor), sum)
    if result.opts.transparent:
      if mode == PairedMode:
        var writeCount, readCount = 0
        var writePart, readPart = FieldId(0)
        for i, f in result.layouts[RootLayout].fields:
          if not f.opts.noWrite:
            inc writeCount
            writePart = i
          if not f.opts.noRead:
            inc readCount
            readPart = i
        if writeCount != 1 or readCount != 1 or writePart != readPart:
          bad(hierarchy[0].name, "transparent in paired schema " & result.name &
              " requires one shared participating field for both directions")
        result.participant = writePart
      else:
        var count = 0
        for i, f in result.layouts[RootLayout].fields:
          if (if result.opts.reading: f.opts.noRead else: f.opts.noWrite): continue
          inc count
          result.participant = i
        if count != 1:
          bad(hierarchy[0].name, "transparent requires exactly one field for " & direction & " on " &
              result.name & "; found " & $count)
      template pf: Field = result.layouts[RootLayout].fields[result.participant]
      if pf.opts.withCodec.hasMore or pf.opts.viaWire.hasMore:
        bad(pf.decl.name, "conflicting node strategies on " & pf.opts.label &
            ": transparent participant cannot also use with or via; move with/via to the model")
  else:
    var arm = sum.firstChild
    skip arm
    while arm.hasMore:
      if arm.tagText != "of": bad(arm, "expected a sum constructor")
      var payload = arm.firstChild
      skip payload
      for ctor in arm.firstChild.children:
        let branch = layout(parts, ctx, ctor, payload)
        let tag = result.opts.tag
        if result.opts.tagging.kind == InternalTag:
          for f in branch.fields:
            let readConflict = mode != WriteOnlyMode and tag in f.inputs
            let writeConflict = mode != ReadOnlyMode and not f.opts.noWrite and tag == f.output
            if readConflict or writeConflict:
              bad(f.decl.name, "internal tag conflicts with field " & f.opts.label & ": " & tag &
                  " [" & formatLoc(result.location) & " vs " & formatLoc(f.decl.name.info) & "]")
        for prev in result.layouts:
          if prev.wire == branch.wire: bad(ctor, "duplicate constructor name: " & branch.wire & " on " & result.name &
              " (" & spelling(prev.ctor) & ", " & spelling(ctor) & ")")
        result.layouts.add branch
      skip arm
  for shape in result.layouts:
    for f in shape.fields:
      if f.opts.noWrite and f.opts.noRead: continue
      var seenAlias: seq[SymId] = @[]
      checkFieldAliases(f.decl.typ, declarations, origin, seenAlias)
  for shape in result.layouts:
    for f in shape.fields:
      if mode != PairedMode and not f.opts.paired: continue
      if f.opts.noWrite and f.opts.noRead: continue
      if f.opts.withCodec.hasMore or f.opts.viaWire.hasMore:
        continue
      var seen: seq[SymId] = @[]
      checkNestedPair(f.decl.typ, f.decl.name, declarations, origin, rootName, f.opts.label, seen)
  for shape in result.layouts:
    for f in shape.fields:
      if not f.opts.viaWire.hasMore: continue
      let excludedDir = if direction == "deserialize": f.opts.noRead else: f.opts.noWrite
      let needPair = (mode == PairedMode or f.opts.paired) and not (f.opts.noWrite and f.opts.noRead)
      let needBoundary = publicBoundary and not excludedDir
      if needPair or needBoundary:
        let nextPath = if boundaryPath == "": f.opts.label else: boundaryPath & " -> " & f.opts.label
        viaChecks.add ViaCheck(
          wire: f.opts.viaWire,
          opts: f.opts,
          path: nextPath,
          rootName: rootName,
          checkPair: needPair,
          publicBoundary: needBoundary
        )
  for shape in result.layouts:
    if shape.choices.len > 0:
      let est = estimateRecord(buildRecordSpec(shape, RootRecord))
      if est.exceeds:
        bad(hierarchy[0].name,
          "variant constructor expansion exceeds limit (" & $est.limit & ") on " & result.name &
          "; split independent case blocks into separate child records")
  if publicBoundary:
    result.checkPublicBoundary(ctx, visited, visitedNames, viaChecks)

proc analyze*(model, declarations: NifCursor; hierarchy: seq[TypeDecl];
              origin, direction, site: string; mode = PairedMode; publicBoundary = false;
              rootRefs = 0): Schema {.raises: SchemaError.} =
  var visited: seq[BoundaryKey] = @[]
  var visitedNames: seq[string] = @[]
  var viaChecks: seq[ViaCheck] = @[]
  if hierarchy.len != 0:
    visited.add (sym: hierarchy[0].name.symId, refs: rootRefs)
    visitedNames.add $rootRefs & ":" & hierarchy[0].name.symId.symText
  result = analyzeImpl(model, declarations, hierarchy, origin, direction, site, mode, publicBoundary, "", rootRefs,
      visited, visitedNames, viaChecks)
  result.viaChecks = ensureMove(viaChecks)

type ForwardStep* = object
  ## Only the access path and the type participate in the recursion check.
  decl*: Local
  name*, label*, owner*: string
  depth*: int

func step*(f: Field; reading: bool): ForwardStep =
  if f.opts.withCodec.hasMore or f.opts.viaWire.hasMore: return ForwardStep()
  result = ForwardStep(decl: f.decl, name: f.name, label: f.opts.label, owner: f.opts.owner, depth: f.opts.depth)

proc forwardedField*(model, defs: NifCursor; hierarchy: seq[TypeDecl]; origin, direction: string): ForwardStep =
  # This is a potential edge, not a request to derive the next type. A
  # custom overload can own it instead. Leave diagnostics to its own body.
  result = ForwardStep()
  if hierarchy.len == 0: return
  let decl = hierarchy[0]
  try:
    if not options(decl.pragmas, spelling(decl.name), origin, true).transparent: return
    let dirMode = if direction == "deserialize": ReadOnlyMode else: WriteOnlyMode
    let next = analyze(model, defs, hierarchy, origin, direction, "", dirMode)
    result = next.layouts[RootLayout].fields[next.participant].step(next.opts.reading)
  except SchemaError: discard
