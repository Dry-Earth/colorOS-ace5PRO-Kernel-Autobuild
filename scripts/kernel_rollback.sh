#!/usr/bin/env bash
# Discard uncommitted changes in a kernel work tree and return to the last
# committed snapshot.  Successful feature patches are committed with
# kernel_snapshot.sh, so this only ever removes the change from the currently
# failing step and never earlier features.
set -euo pipefail

kernel="${1:?kernel dir required}"

git -C "${kernel}" reset --hard -q HEAD
git -C "${kernel}" clean -fdq

echo "kernel tree rolled back to $(git -C "${kernel}" rev-parse --short HEAD)"
