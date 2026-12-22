#!/usr/bin/env bash
# The one check of this folder, with no argument: the package passes the local rules of a publish, the test
# program builds and passes, and the example builds. Exit 0 is a pass. It checks no proof; see README.md.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)

# The distroless image bell builds in, which also runs the test program where the machine can't.
runner_image="gcr.io/distroless/static-debian13@sha256:7f8dc7b7524fd10b4b855490a1837aacb4fb0be153f80e181c56902210f6a94f"

command -v bell >/dev/null || {
  echo "check.sh: bell is not on the PATH: npm install --global rattlebell" >&2
  exit 1
}

echo "== the package"
(cd "$root/packages/beasync" && bell publish --dry-run)

build() {
  echo "== $1"
  (cd "$root/$1" && bell toolchain install && bell install && bell build)
}
build tests
build examples/echo_server

echo "== run the tests"
folder="$root/tests/.rattlebell/build"
if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ]; then
  "$folder/async_tests"
else
  docker run --rm --platform linux/amd64 --network none \
    --volume "$folder:/build:ro" "$runner_image" /build/async_tests
fi
echo "check.sh: everything passed"
