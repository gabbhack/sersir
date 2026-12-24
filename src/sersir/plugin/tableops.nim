## Select only std/tables operations, even when the key or value contributes
## attached overloads. Use the same compiler-only anchor as binding.nim.
{.feature: "staticContracts".}
import plugins, std/tables, anchors

proc expand(input: NifCursor): NifBuilder =
  var arg = callArgs(input)
  # As in derivecodec, keep the expansion until the adapter is concrete:
  # otherwise rechecking a generic body reopens the resolved call.
  let inst = arg.firstChild
  if inst.kind == Symbol:
    let decl = findDecl(loadTypeDefinitions(), inst.symId)
    if not decl.hasMore: return needTypes(inst.symId)
    if isTypevarDecl(decl): return deferExpansion()
  skip arg
  var ops = createTree()
  if pluginName(input) == "tableStore": ops.bindSym "[]="
  else: ops.bindSym "contains"
  result = createTree()
  result.withTree StmtsS, input.info:
    var anchor = ""
    ensureAnchor(anchor)
    result.declareAnchor(anchor, input.info)
    result.withTree CallS, input.info:
      result.withTree CchoiceX, input.info:
        result.addSymUse anchor, input.info
        for sym in snapshot(ops).children: result.addSubtree sym
      while arg.hasMore:
        result.addSubtree arg
        skip arg

saveTree expand(loadPluginInput())
