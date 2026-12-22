import plugins

let input = loadPluginInput()
var output = createTree()
output.withTree CallS, input.info:
  output.withTree CchoiceX, input.info:
    var f = callArgs(input)
    while f.hasMore:
      output.addSubtree f
      skip f
  output.addIntLit 5
saveTree move(output)
