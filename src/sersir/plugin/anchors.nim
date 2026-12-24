{.feature: "staticContracts".}
import plugins

# On this compiler even a closed choice is extended with operations
# attached to the arguments under its first symbol's basename. Lead it
# with a non-callable symbol in the compiler-only namespace. Share one
# such constant across all closed calls in a scope.
proc ensureAnchor*(anchor: var string) =
  if anchor == "": anchor = "`" & genSym().symText

proc addAnchor*(tree: var NifBuilder; anchor: var string; info: LineInfo) =
  ensureAnchor(anchor)
  tree.addSymUse anchor, info

proc declareAnchor*(tree: var NifBuilder; anchor: string; info: LineInfo) =
  if anchor != "":
    tree.withTree ConstS, info:
      tree.addSymDef anchor, info
      tree.addEmptyNode3()
      tree.addIntLit 0
