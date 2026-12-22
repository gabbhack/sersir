import plugins, std/syncio

let input = loadPluginInput()
echo renderNode(input)
var output = createTree()
output.withTree StmtsS, input.info: discard
saveTree move(output)
