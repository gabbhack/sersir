#!/bin/bash
# Source this file for an interactive shell with the CI toolchain.
set -euo pipefail
track=${1:-pinned}
base=${2:-${RUNNER_TEMP:-$HOME/.cache}/sersir-compiler}
case $track in
  pinned) revision=e5cbbd7794d574cfa4be22057ba1f9c851d80b74 ;;
  latest) revision=${RESOLVED_REVISION:-$(git ls-remote --exit-code https://github.com/nim-lang/nimony.git HEAD | cut -f1)} ;;
  *) echo 'expected pinned or latest' >&2; exit 2 ;;
esac
[[ $revision =~ ^[a-f0-9]{40}$ ]]
nim="nim-2.4.4"
home="$base/$revision"
export PATH="$home/$nim/bin:$PATH" NIMONY="$home/nimony/bin/nimony"
if [[ ${3:-} == resolve ]]; then
  echo "revision=$revision" >> "$GITHUB_OUTPUT"
  echo "directory=$home" >> "$GITHUB_OUTPUT"
  echo "NIMONY=$NIMONY" >> "$GITHUB_ENV"
  echo "$home/$nim/bin" >> "$GITHUB_PATH"
  exit 0
fi
if [[ ! -x $NIMONY || ! -f $home/complete ]]; then
  mkdir -p "$home"
  (
    cd "$home"
    archive="$nim-linux_x64.tar.xz"
    curl -fsSL --retry 3 "https://nim-lang.org/download/$archive" -o "$archive"
    echo "8b6b8f7c633d2dd90051dbf22ab3b7cbac24a59d33dcf9a6426dceac2ac4ecd2  $archive" | sha256sum -c -
    tar xf "$archive"
    rm "$archive"
    git init -q nimony
    cd nimony
    git fetch -q --depth=1 https://github.com/nim-lang/nimony.git "$revision"
    git checkout -q --detach FETCH_HEAD
    test "$(git rev-parse HEAD)" = "$revision"
    nim c -d:release -o:bin/hastur src/hastur/hastur.nim
    bin/hastur build all
    bin/nimony --version
    touch ../complete
  )
fi
printf 'Nimony %s (%s)\n' "$revision" "$track"
"$NIMONY" --version
