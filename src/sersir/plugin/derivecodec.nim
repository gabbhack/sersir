## Untyped block plugin. Type and callback expressions stay as NIF subtrees.
import plugins, generate
import schema

proc clean(dest: var NifBuilder; n: NifCursor) =
  # Drop only the annotation slots we parsed. Keep field types and locations.
  if n.kind != TagLit:
    dest.addSubtree n
  elif n.otherKind == PragmasU:
    dest.withTree PragmasU, n.info:
      for p in n.children:
        if p.kind == Ident and p.identText in ["inheritable", "final", "acyclic"]: dest.addSubtree p
  elif n.otherKind == FldU:
    let f = n.asLocal
    dest.withTree FldU, n.info:
      dest.addSubtree f.name
      dest.addSubtree f.exported
      dest.addEmptyNode(f.pragmas.info)
      dest.addSubtree f.typ
      dest.addSubtree f.val
  else:
    dest.openTree(n.tagId, n.info)
    for child in n.children: dest.clean(child)
    dest.closeTree()

proc transform(input: NifCursor): NifBuilder =
  let declarations = callArgs(input)
  var models: seq[Schema] = @[]
  try:
    for node in declarations.children: models.add analyze(node, declarations)
  except SchemaError as e:
    return errorTree(e.msg, e.where)
  result = createTree()
  result.withTree StmtsS, declarations.info:
    for node in declarations.children: result.clean(node)
    for m in models: result.generate(m)

saveTree transform(loadPluginInput())
