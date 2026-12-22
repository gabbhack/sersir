import plugins

proc answer(input, defs: NifCursor): NifBuilder =
  let name = callArgs(input)
  if not findDecl(defs, name.symId).hasMore:
    return needTypes(name.symId)
  result = createTree()
  result.withTree StmtsS, input.info:
    discard

saveTree answer(loadPluginInput(), loadTypeDefinitions())
