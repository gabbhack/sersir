## The release tools share the repositories' one-line requires and checkout formats.
import std/[strutils, syncio]

func isSha*(s: string): bool =
  if s.len != 40: return false
  for c in s:
    if c notin {'0'..'9', 'a'..'f'}: return false
  result = true

func coreDependency(lines: openArray[string]): tuple[line, first, last: int] =
  const Url = "\"https://github.com/gabbhack/sersir"
  const Invalid = (-1, 0, 0)
  result = Invalid
  for i, line in lines:
    let s = line.strip()
    if not s.startsWith("requires "): continue
    let arg = s["requires ".len .. ^1].strip()
    if not arg.startsWith(Url & "#") and not arg.startsWith(Url & "\""): continue
    let start = line.find(Url)
    let last = arg.find('"', Url.len)
    if last < 0 or result.line >= 0: return Invalid
    let tail = arg[last + 1 .. ^1].strip()
    if tail.len > 0 and not tail.startsWith("#"): return Invalid
    result = (i, start + Url.len, start + last)

proc extractNimbleCoreSha*(file: string): string {.raises.} =
  let lines = readFile(file).split('\n')
  let pin = coreDependency(lines)
  if pin.line < 0 or pin.last <= pin.first + 1: return ""
  let sha = lines[pin.line][pin.first + 1 ..< pin.last]
  result = if isSha(sha): sha else: ""

proc replaceNimblePin*(file, sha: string): bool {.raises.} =
  var lines = readFile(file).split('\n')
  let pin = coreDependency(lines)
  if pin.line < 0 or not isSha(sha): return false
  let line = lines[pin.line]
  lines[pin.line] = line[0 ..< pin.first] & "#" & sha & line[pin.last .. ^1]
  writeFile(file, lines.join("\n"))
  result = extractNimbleCoreSha(file) == sha

func workflowPin(lines: openArray[string]; slug: string): tuple[line: int; sha: string] =
  ## Only a sibling ref of the requested repository is a valid pin.
  const Invalid = (-1, "")
  result = Invalid
  var indent = -1
  var found = false
  for i, line in lines:
    let s = line.strip()
    if s.len == 0 or s.startsWith("#"): continue
    let depth = line.len - line.strip(trailing = false).len
    if depth < indent or s.startsWith("repository:"): indent = -1
    if s == "repository: " & slug:
      if found: return Invalid
      found = true
      indent = depth
    elif indent == depth and s.startsWith("ref:"):
      let sha = s["ref:".len .. ^1].strip()
      if result.line >= 0 or not isSha(sha): return Invalid
      result = (i, sha)

proc extractWorkflowRef*(file, slug: string): string {.raises.} =
  result = workflowPin(readFile(file).split('\n'), slug).sha

func updateRef(lines: var seq[string]; slug, sha: string): bool =
  let pin = workflowPin(lines, slug)
  if pin.line < 0 or not isSha(sha): return false
  lines[pin.line] = lines[pin.line].replace(pin.sha, sha)
  result = true

proc replaceWorkflowRef*(file, slug, sha: string) {.raises.} =
  var lines = readFile(file).split('\n')
  if not updateRef(lines, slug, sha): raise ErrorCode.ValueError
  writeFile(file, lines.join("\n"))

func onlyAdapterPinsChanged*(before, after: string): bool =
  var old = before.split('\n')
  let current = after.split('\n')
  for slug in ["gabbhack/sersir_json", "gabbhack/sersir_msgpack", "gabbhack/sersir_postcard"]:
    if not updateRef(old, slug, workflowPin(current, slug).sha): return false
  result = before != after and old == current
