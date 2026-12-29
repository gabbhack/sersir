# Documentation site

[The Sersir handbook](https://gabbhack.github.io/sersir/) combines the core
and three adapter checkouts. Dagon generates the API from source comments.
[Zensical](https://zensical.org/docs/) builds the guides, search index and
example pages. [The assembler](../tools/site.nim) runs in Nimony.

## Build locally

Use the [supported Nimony compiler](../docs/compiler.md) and check out the
adapters at the revisions in [the integration job](../.github/workflows/ci.yml).
From the Sersir root, install Zensical in a virtual environment as CI does.

```bash
python3 -m venv nimcache/zensical
source nimcache/zensical/bin/activate
python3 -m pip install zensical==0.1.8
tools/ci.sh site ../sersir_json ../sersir_msgpack ../sersir_postcard
```

Serve `nimcache/site` with a local HTTP server. Check the four covers,
chapter links, search, theme switch, example copying and API links. Each
successful build replaces that directory.
For just the API, use `tools/ci.sh docs` with the same three paths and
open `nimcache/docs/api.html`. That step runs without Zensical.

## Edit the site

- Edit guides in the owning repository's `docs/`. Add pages to [the navigation](mkdocs.yml).
  Links to guides and examples stay local. Source links use the checkout's commit.
- Add a runnable `examples/*.nim` file and list it in `examples/README.md`.
  The site publishes every file for download. Use `<!-- example: name.nim -->`
  where the index should show a program in full.
  Run [the example tests](../CONTRIBUTING.md#verification) before sending a change.
- Update the relevant [llms.txt](https://llmstxt.org/) index. The published
  [core index](../llms.txt) links to the adapters. Each adapter has its own
  index under `json/`, `msgpack/` or `postcard/`. Link to the Markdown copy
  (`guide/codecs.md`), a runnable program or a generated API page.
- [The template](main.html) shares chapter links between each cover and its
  margins. Keep the [full contents](index.md.in) and [API directory](reference.md.in)
  in sync with them. The Dagon pages share the same [stylesheet](sersir.css)
  and [theme switch](paper.js). The running header identifies the volume
  for guides and API pages alike.
- [The code formatter](fences.py) extends the Pygments lexers included with
  Zensical. Use `nim` for runnable Nimony examples and `nimrod` for fragments
  such as the two paths on the [architecture map](../docs/architecture.md).
  Use `json` for a complete JSON document.
- Mark the opening sentence, program and output with two `<!-- cover -->`
  comments in the [core README](../README.md) or the adapter’s `docs/guide.md`.
  The build checks the core example against [issue_cache.nim](../examples/issue_cache.nim)
  and inserts it at the matching marker in [the main contents](index.md.in).
- Each book uses its repository's `assets/logo.svg`. Match the plate color
  in the stylesheet to the background of the corresponding SVG. The main
  cover embeds the tape so its CSS animation starts once per page load.
  Reload the page with a warm cache to check playback. With reduced motion
  enabled, the cover stays still.

## Publish

Set **Settings → Pages → Build and deployment → Source** to **GitHub Actions**
in `gabbhack/sersir`. The [CI workflow](../.github/workflows/ci.yml) builds
the site from the same four revisions used by integration. A pull request
produces a `github-pages` artifact for review. Download and extract its
`artifact.tar` to preview it with a local HTTP server.

After both jobs pass on a push to `main`, a separate deployment job publishes
that artifact to [gabbhack.github.io/sersir/](https://gabbhack.github.io/sersir/).
Only that job has Pages and OIDC write permissions. A change to an adapter
reaches the site when the core updates its [release pins](../CONTRIBUTING.md#release-verification).
See [GitHub's Pages workflow guide](https://docs.github.com/en/pages/getting-started-with-github-pages/using-custom-workflows-with-github-pages)
for environment and deployment settings.

## Preview the retry delay in NimPlay

The [retry delay](../docs/conversions.md#check-a-retry-delay) is a standalone
program. The handbook checks it with Nimony. The optional preview runs the
same source with Nim 2.4.4 in the browser. Sersir examples that require
Nimony plugins stay static. The ordinary **Run in Playground** link opens
the original code with Nimony 0.6.5 even when the embed cannot load.

Build the handbook first. Use a trusted local checkout of
[NimPlay with Embed support](https://github.com/gabbhack/nimplay/pull/61)
with Node 24.20+, Chromium, the installed dependencies and a built editor
containing Nim 2.4.4. Follow the [Embed guide](https://github.com/gabbhack/nimplay/blob/9de021d840841b145aaae971c90e72e7f634fb49/EMBED.md).
From the Sersir root, set the path and run

```bash
nimplay=$(realpath ../nimplay)
(cd "$nimplay" && npm run build:sdk -- --version 1.0.0 \
  --public-base https://static.example.org/nimplay/ \
  --playground-base https://nimplay.eu.org/)
node site/nimplay.mjs "$nimplay"
NODE_PATH="$nimplay/node_modules" node --test site/nimplay.test.cjs
python3 -m http.server 8080 --bind 127.0.0.1 --directory nimcache/preview
```

Open [Check a retry delay](http://127.0.0.1:8080/sersir/guide/conversions/#check-a-retry-delay).
Run loads the verified program. Edit `1500` to `2000`, then choose
**Compile and check** to download the compiler and test the new output.
Reset returns to the prepared program.

Only the preview loads `nimplay.css` and the pinned script from the local
mirror. Line numbers and highlighting leave the copied source intact.
**Edit** shows the standard input field. If the script fails, readers
see the original instructions and the Nimony link.
The producer compares the Markdown fence marked `nimplay:retry-delay` with
the highlighted HTML before preparing the program. Only build reviewed
examples because Nim can run code during compilation. Rerun the preview
after rebuilding the handbook or SDK. Keep `nimcache/preview` local. The
Pages artifact in `nimcache/site` contains no preview scripts or programs.
