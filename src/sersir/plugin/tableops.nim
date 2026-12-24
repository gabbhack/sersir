## Select only std/tables operations, even when the key or value contributes
## attached overloads. A private, non-callable first symbol prevents Nimony
## from using the operation's name for type-bound lookup (as in binding.nim).
{.feature: "staticContracts".}
import plugins, std/tables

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
  let anchor = arg
  skip arg
  var ops = createTree()
  if pluginName(input) == "tableStore": ops.bindSym "[]="
  else: ops.bindSym "contains"
  result = createTree()
  result.withTree StmtsS, input.info:
    result.withTree CallS, input.info:
      result.withTree CchoiceX, input.info:
        result.addSubtree anchor
        for sym in snapshot(ops).children: result.addSubtree sym
      while arg.hasMore:
        result.addSubtree arg
        skip arg

saveTree expand(loadPluginInput())
