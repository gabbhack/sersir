# Set up Nimony

Sersir 1.0 supports [Nimony 0.6.5 at `e5cbbd77`](https://github.com/nim-lang/nimony/commit/e5cbbd7794d574cfa4be22057ba1f9c851d80b74)
on Linux x86-64. Use `nimony` and the `pnak` package manager from the
same build.

## Install the tools

In a fresh Bash session, use the [setup script](../tools/nimony.sh)
from the release candidate. It needs Git, curl, tar, xz, a C toolchain
and a working internet connection for the first build.

```bash
git clone --depth 1 --branch release/1.0-work https://github.com/gabbhack/sersir.git
source sersir/tools/nimony.sh pinned
export PATH="${NIMONY%/*}:$PATH"
nimony --version
command -v pnak
```

After 1.0 reaches `main`, omit `--branch release/1.0-work`. If you already
have the matching checkout, start at `source`. The script caches the
compiler under `~/.cache/sersir-compiler` by default. Repeat the `source`
and `export` lines in new shells.

## Backend support

Save the [first example](start.md#rename-an-issue) in a project with its
[dependencies installed](start.md#install). Use either backend.

```sh
nimony c -r example.nim
nimony n -r example.nim
```

The first command compiles through C. The second uses native code.
Both support debug and release builds with `atomicArc`, `arc`, `orc` or `yrc`.
LLVM is unsupported for this release.

## If a model stops compiling

- Put all model options inside one unqualified marker, such as
  `{.serde(renameAll(SnakeCase)).}`. A second custom type annotation may
  be lost on this compiler.
- If a type mixes a native sum and an explicit `case` selector, put the
  [native sum first](models.md#choose-a-named-sum-layout).
- If the failure began after upgrading, check the exact compiler
  revision and [update the adapters together](release.md#moving-from-protocol-3-to-4).
