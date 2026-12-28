# Set up Nimony

Sersir 1.0 supports [Nimony 0.6.5 at `e5cbbd77`](https://github.com/nim-lang/nimony/commit/e5cbbd7794d574cfa4be22057ba1f9c851d80b74)
on Linux x86-64. Use `nimony` and the `pnak` package manager from the
same build.

## Install the tools

In a fresh Bash session, use the [setup script](../tools/nimony.sh)
from Sersir. It needs Git, curl, tar, xz, a C toolchain
and a working internet connection for the first build.

```bash
git clone --depth 1 https://github.com/gabbhack/sersir.git
source sersir/tools/nimony.sh pinned
export PATH="${NIMONY%/*}:$PATH"
nimony --version
command -v pnak
```

If you already have the matching checkout, start at `source`. The script caches the
compiler under `~/.cache/sersir-compiler` by default. Repeat the `source`
and `export` lines in new shells.

## Backend support

Save the [issue list](start.md#read-a-page-of-issues) in a project with its
[dependencies installed](start.md#install). Build a release binary with either backend.

```sh
nimony c -d:release example.nim
nimony n -d:release example.nim
```

The first command compiles through C. The second uses native code.
Both support debug and release builds with `atomicArc`, `arc`, `orc` or `yrc`.
LLVM is unsupported for this release.

## If a model stops compiling

- Check [the placement of model options](annotations.md#paired-and-directional-declarations)
  if Nimony ignores a custom annotation.
- If a type mixes a native sum and an explicit `case` selector, put the
  [native sum first](models.md#choose-a-named-sum-layout).
- Check that Nimony matches the revision above and that the adapters
  share the same Sersir dependency.
