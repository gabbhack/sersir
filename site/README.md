# Documentation site

[The Sersir handbook](https://gabbhack.github.io/sersir/) combines the core
and three adapter checkouts. Dagon generates the API from source comments.
[Zensical](https://zensical.org/docs/) builds the guides, search index and
example pages. [The assembler](../tools/site.nim) runs in Nimony.

## Build locally

Use the [supported Nimony compiler](../docs/compiler.md) and install the
Zensical CLI on `PATH`. CI uses `pipx` to isolate the generator and its
dependencies. Check out the adapters at the revisions in
[the integration job](../.github/workflows/ci.yml). From the Sersir root, run

```bash
pipx install zensical==0.1.8
tools/ci.sh site ../sersir_json ../sersir_msgpack ../sersir_postcard
```

Serve `nimcache/site` with a local HTTP server to check search, the
format selector and the API links. Each successful build replaces that directory.
For just the API, use `tools/ci.sh docs` with the same three paths and
open `nimcache/docs/api.html`. That step runs without Zensical.

## Edit the site

- Edit guides in the owning repository's `docs/`. Add pages to [the navigation](mkdocs.yml).
  Links to guides and examples stay local. Source links use the checkout's commit.
- Add a runnable `examples/*.nim` file and list it in `examples/README.md`.
  The build includes the source verbatim and publishes the original file.
  Run [the example tests](../CONTRIBUTING.md#verification) before sending a change.
- Update the relevant [llms.txt](https://llmstxt.org/) index. The published
  [core index](../llms.txt) links to the adapters. Each adapter has its own
  index under `json/`, `msgpack/` or `postcard/`. Link to the Markdown copy
  (`guide/codecs.md`), a runnable program or a generated API page.
- Edit the [home page](index.md.in), [API directory](reference.md.in)
  and [styles](sersir.css) here. The wire
  samples match [the shared fixture](../tests/integration/positional/reading.nim).

## Publish

Set **Settings → Pages → Build and deployment → Source** to **GitHub Actions**
in `gabbhack/sersir`. The [CI workflow](../.github/workflows/ci.yml) builds
the site from the same four revisions used by integration. A pull request
produces a `github-pages` artifact for review. Download and extract its
`artifact.tar` to preview it with a local HTTP server.

After both jobs pass on a push to `main`, a separate deployment job publishes
that artifact to [gabbhack.github.io/sersir/](https://gabbhack.github.io/sersir/).
Only that job has Pages and OIDC write permissions. A change to an adapter
reaches the site when the core updates its [release pins](../docs/release.md#release-verification).
See [GitHub's Pages workflow guide](https://docs.github.com/en/pages/getting-started-with-github-pages/using-custom-workflows-with-github-pages)
for environment and deployment settings.
