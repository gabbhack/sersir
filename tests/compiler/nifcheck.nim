import plugins, std/syncio
let inp = loadPluginInput()
let typ = callArgs(inp)
let defs = loadTypeDefinitions()
if not defs.firstChild.hasMore:
  saveTree needTypes(typ.symId)
else:
  echo renderNode(defs)
  var b = createTree()
  b.withTree StmtsS, inp.info: discard
  saveTree move(b)
