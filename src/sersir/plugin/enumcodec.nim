## Build unambiguous default enum codecs directly from declared enum members.
## Verify injectivity across the entire enum before emitting any operation.
{.feature: "staticContracts".}
import plugins, schema, anchors
import std/algorithm
import sersir/[protocol, keys]

type EnumEntry = tuple[wire: string, sym: SymId]
func compareEnumEntries(a, b: EnumEntry): int = cmp(a.wire, b.wire)

proc emitReject(dest: var NifBuilder; anchor: var string; message: string; info: LineInfo) =
  dest.withTree CallS, info:
    dest.withTree CchoiceX, info:
      dest.addAnchor(anchor, info)
      dest.bindSym "reject"
    dest.bindSym "invalidValue"
    dest.addStrLit message

proc generateEnumWrite(dest: var NifBuilder; members: seq[EnumMember]; value, target: SymId;
    holey: bool; info: LineInfo) =
  var anchor = ""
  if holey: ensureAnchor(anchor)
  dest.withTree StmtsS, info:
    dest.declareAnchor(anchor, info)
    dest.withTree CaseS, info:
      dest.addSymUse value, info
      for m in members:
        dest.withTree OfU, info:
          dest.withTree RangesU, info:
            dest.addSymUse m.sym.symId, info
          dest.withTree StmtsS, info:
            dest.withTree AsgnS, info:
              dest.addSymUse target, info
              dest.addStrLit m.wire
      if holey:
        dest.withTree ElseU, info:
          dest.withTree StmtsS, info:
            dest.emitReject(anchor, "invalid enum value", info)

proc generateEnumRead(dest: var NifBuilder; members: seq[EnumMember]; name, target: SymId; info: LineInfo) =
  var entries: seq[EnumEntry] = @[]
  for m in members: entries.add (wire: m.wire, sym: m.sym.symId)
  sort(entries, compareEnumEntries)
  var anchor = ""
  ensureAnchor(anchor)
  let namesSym = genSym()
  let planSym = genSym()
  let hitSym = genSym()
  dest.withTree StmtsS, info:
    dest.declareAnchor(anchor, info)
    dest.withTree ConstS, info:
      dest.addSymDef namesSym, info
      dest.addEmptyNode3()
      dest.withTree BracketX, info:
        for e in entries: dest.addStrLit e.wire
    dest.withTree ConstS, info:
      dest.addSymDef planSym, info
      dest.addEmptyNode3()
      dest.withTree BracketX, info:
        dest.addIntLit 0
    dest.withTree LetS, info:
      dest.addSymDef hitSym, info
      dest.addEmptyNode3()
      dest.withTree CallS, info:
        dest.withTree CchoiceX, info:
          dest.addAnchor(anchor, info)
          dest.bindSym "plannedIndex"
        dest.addSymUse name, info
        dest.addSymUse namesSym, info
        dest.addSymUse planSym, info
    dest.withTree IfS, info:
      dest.withTree ElifU, info:
        dest.withTree NotX, info:
          dest.withTree DotX, info:
            dest.addSymUse hitSym, info
            dest.addIdent "found"
        dest.withTree StmtsS, info:
          dest.emitReject(anchor, "unknown enum value", info)
    dest.withTree CaseS, info:
      dest.withTree CallS, info:
        dest.withTree CchoiceX, info:
          dest.addAnchor(anchor, info)
          dest.bindSym "checkedSpelling"
        dest.withTree DotX, info:
          dest.addSymUse hitSym, info
          dest.addIdent "id"
        dest.addIntLit entries.len
      for i, e in entries:
        dest.withTree OfU, info:
          dest.withTree RangesU, info:
            dest.addIntLit i
          dest.withTree StmtsS, info:
            dest.withTree AsgnS, info:
              dest.addSymUse target, info
              dest.addSymUse e.sym, info
      dest.withTree ElseU, info:
        dest.withTree StmtsS, info:
          dest.emitReject(anchor, "unknown enum value", info)

proc expand(input, defs: NifCursor): NifBuilder {.raises: SchemaError.} =
  let op = pluginName(input)
  if op notin ["ssEnumWrite", "ssEnumRead"]: bad(input, "unknown enum operation")
  var arg = callArgs(input)
  # Defer until both adapter and enum type are concrete.
  let inst = if arg.typeKind == TupleT: arg.firstChild else: arg
  if inst.kind == Symbol:
    let ad = findDecl(defs, inst.symId)
    if not ad.hasMore: return needTypes(inst.symId)
    if isTypevarDecl(ad): return deferExpansion()
  skip arg
  var typ = if arg.typeKind == TupleT: arg.firstChild else: arg
  var seen: seq[SymId] = @[]
  var decl = default(TypeDecl)
  while true:
    if typ.kind != Symbol: bad(typ, "expected a nominal enum type")
    if typ.symId in seen: bad(typ, "cyclic enum type")
    seen.add typ.symId
    let n = findDecl(defs, typ.symId)
    if not n.hasMore: return needTypes(typ.symId)
    if isTypevarDecl(n): return deferExpansion()
    if n.stmtKind != TypeS: bad(typ, "expected an enum type")
    decl = n.asTypeDecl
    if decl.body.kind == Symbol:
      typ = decl.body
      continue
    break
  let members = enumMapping(decl)
  let holey = decl.body.typeKind == OnumT
  skip arg
  result = createTree()
  if op == "ssEnumWrite":
    if arg.exprKind != TupconstrX: bad(arg, "expected enum write operands")
    var item = arg.firstChild
    skip item # tuple type
    let value = item
    skip item
    let target = item
    if value.kind != Symbol or target.kind != Symbol: bad(arg, "expected enum write symbols")
    result.generateEnumWrite(members, value.symId, target.symId, holey, input.info)
  else:
    let name = arg
    skip arg
    if arg.exprKind != TupconstrX: bad(arg, "expected enum read target")
    var target = arg.firstChild
    skip target # tuple type
    if name.kind != Symbol or target.kind != Symbol: bad(arg, "expected enum read symbols")
    result.generateEnumRead(members, name.symId, target.symId, input.info)

try: saveTree expand(loadPluginInput(), loadTypeDefinitions())
except SchemaError as e: saveTree errorTree(e.msg, e.where)
