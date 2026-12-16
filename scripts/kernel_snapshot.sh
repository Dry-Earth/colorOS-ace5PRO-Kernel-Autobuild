#!/usr/bin/env bash
# Commit the current kernel tree state as a rollback baseline.  Called after a
# feature patch has been applied and verified, so a later failing step can be
# rolled back without discarding earlier successful features.
set -euo pipefail

kernel="${1:?kernel dir required}"
message="${2:-kernel feature patch}"

git -C "${kernel}" add -A
if git -C "${kernel}" diff --cached --quiet; then
  echo "kernel snapshot: no changes to commit (${message})"
  exit 0
fi

git -C "${kernel}" -c user.name=ci -c user.email=ci@localhost \
  commit -qm "${message}"
echo "kernel snapshot: $(git -C "${kernel}" rev-parse --short HEAD) ${message}"
