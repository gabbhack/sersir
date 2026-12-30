## Share one plugin build for enums and standard bookkeeping operations.
## Bind library calls here to keep them out of type-bound lookup.
{.feature: "staticContracts".}
import plugins, std/[tables, opt], anchors, enumcodec
from schema import SchemaError

proc nilDefault(n: NifCursor): bool =
  # HasDefault accepts T(nil) even for a non-nil ref. Check the resolved
  # initializer, so a model's own default(T) still works.
  if n.exprKind == ConvX:
    let c = n.asConversion
    if c.typ.typeKind == RefT and c.operand.exprKind == NilX:
      for part in c.typ.children:
        if part.otherKind == NotnilU: return true
  elif n.exprKind in {ExprX, OconstrX, TupconstrX} or n.otherKind == KvU:
    for child in n.children:
      if nilDefault(child): return true
  result = false

proc expand(input, defs: NifCursor): NifBuilder {.raises: SchemaError.} =
  let op = pluginName(input)
  if op in ["ssEnumWrite", "ssEnumRead"]:
    return expandEnum(input, defs, op == "ssEnumWrite")
  var arg = callArgs(input)
  # As in derivecodec, keep the expansion until the adapter is concrete:
  # otherwise rechecking a generic body reopens the resolved call.
  let inst = arg.firstChild
  if inst.kind == Symbol:
    let decl = findDecl(defs, inst.symId)
    if not decl.hasMore: return needTypes(inst.symId)
    if isTypevarDecl(decl): return deferExpansion()
  skip arg
  # Only tuples reach the plugin entry point: model types would otherwise
  # attach overloads before the closed choice even exists. Splice the typed
  # operands, not a runtime tuple: keep the table lvalue and fresh sinks.
  if arg.exprKind != TupconstrX: return errorTree("expected standard operation arguments", arg)
  arg = arg.firstChild
  skip arg # tuple type
  var ops = createTree()
  case op
  of "ssCheckSlot":
    if nilDefault(arg):
      return errorTree("sersir: cannot default a non-nil reference in an array or tuple", input)
    result = createTree()
    result.withTree StmtsS, input.info: discard
    return
  of "optSome": ops.bindSym "some"
  of "tableStore": ops.bindSym "[]="
  of "tableLookup": ops.bindSym "contains"
  else: return errorTree("unknown standard operation", input)
  result = createTree()
  result.withTree StmtsS, input.info:
    var anchor = ""
    ensureAnchor(anchor)
    result.declareAnchor(anchor, input.info)
    result.withTree CallS, input.info:
      result.withTree CchoiceX, input.info:
        result.addSymUse anchor, input.info
        # bindSym returns one symbol for some, a choice for table operations.
        let bound = snapshot(ops)
        if bound.kind == Symbol: result.addSubtree bound
        else:
          for sym in bound.children: result.addSubtree sym
      while arg.hasMore:
        result.addSubtree arg
        skip arg

try: saveTree expand(loadPluginInput(), loadTypeDefinitions())
except SchemaError as e: saveTree errorTree(e.msg, e.where)
