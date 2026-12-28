## Assemble a project site from the four tested checkouts and fresh Dagon output.
import std/[algorithm, cmdline, os, osproc, strutils, syncio]
import releasepins
from std/dirs import createDir, walkDir, walkDirRec
from std/files import copyFile
from std/paths import path, `$`

const
  GitHub = "https://github.com/gabbhack/"
  Pages = "https://gabbhack.github.io/sersir/"

proc fail(message: string) {.noreturn.} =
  stderr.writeLine("site: " & message)
  quit(1)

proc run(command, dir: string): string {.raises.} =
  let (output, status) = execCmdEx(command, workingDir = dir)
  if status != 0: fail(command & " failed in " & dir & "\n" & output)
  result = output.strip()

proc stagePackage(docs, repo, section: string) {.raises.} =
  let core = section == "guide"
  let name = if core: "sersir" else: "sersir_" & section
  let revision = run("git rev-parse HEAD", repo)
  let blob = GitHub & name & "/blob/" & revision & "/"
  let folder = docs / section
  let examples = folder / "examples"
  createDir(path(examples))
  copyFile(path(repo / "assets/logo.svg"), path(folder / "logo.svg"))
  let index = if core: docs else: folder
  copyFile(path(repo / "llms.txt"), path(index / "llms.txt"))
  let pin = if core: "" else: extractNimbleCoreSha(repo / (name & ".nimble"))
  if not core and not isSha(pin): fail("missing core pin in " & repo)

  for kind, file in walkDir(path(repo / "docs"), relative = true, checkDir = true):
    let filename = $file
    if kind != pcFile or not filename.endsWith(".md"): continue
    var text = readFile(repo / "docs" / filename)
    # Keep guide and example links local. Source code links follow the tested revision.
    text = text.replace("](../examples/README.md)", "](examples/index.md)")
    text = text.replace("](../examples/", "](examples/")
    # Zensical cannot check repository files once their links point to GitHub.
    let links = text.split("](../")
    for i in 1..<links.len:
      let target = links[i].split(')')[0].split('#')[0]
      if not fileExists(repo / target): fail(filename & ": missing " & target)
    text = text.replace("](../", "](" & blob)
    if not core:
      text = text.replace(GitHub & "sersir/blob/" & pin & "/docs/", "../guide/")
      text = text.replace("](guide.md", "](index.md")
    let dest = if filename == "guide.md": "index.md" else: filename
    writeFile(folder / dest, text)

  var overview = readFile(repo / "examples/README.md")
  overview = overview.replace("](../README.md", "](" & blob & "README.md")
  overview = overview.replace("](../docs/guide.md", "](../index.md")
  overview = overview.replace("](../docs/", "](../")
  # Follow the reading order in the overview, with unlisted files last.
  var programs: seq[(int, string)] = @[]
  for kind, file in walkDir(path(repo / "examples"), relative = true, checkDir = true):
    let name = $file
    if kind != pcFile or not name.endsWith(".nim"): continue
    let pos = overview.find("](" & name & ")")
    programs.add ((if pos < 0: overview.len else: pos), name)
  programs.sort(proc(a, b: (int, string)): int =
    if a[0] == b[0]: cmp(a[1], b[1]) else: cmp(a[0], b[0]))
  for entry in programs:
    let program = entry[1]
    let source = readFile(repo / "examples" / program)
    writeFile(examples / program, source)
    overview.add "\n## " & program & "\n\n```nim\n" & source & "```\n"
  writeFile(examples / "index.md", overview)

proc stageApi(docs, html: string) {.raises.} =
  for file in walkDirRec(path(html), relative = true, checkDir = true):
    let rel = $file
    if not rel.endsWith(".html"): continue
    let dest = docs / "api" / rel
    createDir(path(parentDir(dest)))
    let root = "../".repeat(rel.count('/') + 1)
    let volume = rel.split('/')[0].replace(".html", "").replace("sersir_", "")
    let nav = "<script src=\"" & root & "paper.js\"></script>" &
      "<nav class=\"running " & volume & "\" aria-label=\"API\">" &
      "<a class=\"wordmark\" href=\"" & root & "\">Sersir</a>" &
      "<a class=\"contents\" href=\"" & root & "reference/\">API</a>" &
      "<a href=\"" & root & "api/theindex.html\">Symbol index</a>" &
      "<button type=\"button\" class=\"tone\" aria-label=\"Switch color theme\"></button></nav>"
    let head = "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">" &
      "<link rel=\"icon\" href=\"" & root & "guide/logo.svg\"><link rel=\"stylesheet\" href=\"" & root & "sersir.css\">"
    var page = readFile(html / rel).replace("<html>", "<html lang=\"en\">")
    page = page.replace("</title>", " · Sersir API</title>")
    page = page.replace("</head><body>", head & "</head><body class=\"api\">" & nav)
    writeFile(dest, page.replace("ul.decls &gt;", "ul.decls >"))

proc checkIndex(site, file: string) {.raises.} =
  for line in readFile(site / file).splitLines():
    if not line.startsWith("- ["): continue
    let start = line.find("](")
    if start < 0: fail(file & ": " & line)
    let stop = line.find(')', start + 2)
    if stop <= start + 2: fail(file & ": " & line)
    let link = line[start + 2..<stop]
    if not link.startsWith(Pages) or not fileExists(site / link[Pages.len..^1]):
      fail(file & ": missing " & link)

proc main() {.raises.} =
  let args = commandLineParams()
  if args.len != 5: fail("expected WORK CORE JSON MSGPACK POSTCARD")
  let work = args[0]
  let src = args[1] / "site"
  let docs = work / "docs"
  let site = work / "site"
  createDir(path(docs))
  createDir(path(work / "overrides"))
  copyFile(path(src / "main.html"), path(work / "overrides/main.html"))
  copyFile(path(args[1] / "assets/logo.svg"), path(work / "overrides/tape.html"))
  for name in ["mkdocs.yml", "fences.py"]:
    copyFile(path(src / name), path(work / name))
  for asset in ["sersir.css", "paper.js"]:
    copyFile(path(src / asset), path(docs / asset))
  for name in ["index.md", "reference.md"]:
    copyFile(path(src / (name & ".in")), path(docs / name))
  stagePackage(docs, args[1], "guide")
  stagePackage(docs, args[2], "json")
  stagePackage(docs, args[3], "msgpack")
  stagePackage(docs, args[4], "postcard")
  stageApi(docs, work / "html")
  for file in ["index.md", "json/index.md", "msgpack/index.md", "postcard/index.md"]:
    if readFile(docs / file).count("<!-- cover -->") != 2:
      fail(file & ": enclose the opening example between two <!-- cover --> markers")
  # Run beside fences.py so the Markdown formatter is importable.
  echo run("python3 -m zensical build --strict", work)
  # Also ship Markdown so llms.txt clients can read the guides without parsing HTML.
  for file in walkDirRec(path(docs), relative = true, checkDir = true):
    let rel = $file
    if rel.endsWith(".md"): copyFile(path(docs / rel), path(site / rel))
  for file in ["llms.txt", "json/llms.txt", "msgpack/llms.txt", "postcard/llms.txt"]:
    checkIndex(site, file)

try: main()
except ErrorCode as e: fail($e)
