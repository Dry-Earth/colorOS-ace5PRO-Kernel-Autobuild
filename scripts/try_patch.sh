#!/usr/bin/env bash
# Apply a unified diff to a kernel tree, reverting only this patch on failure.
# Usage: try_patch.sh <kernel-dir> <patch-file> <feature-name>
#
# Successful feature patches are committed between workflow steps, so the
# rollback resets to the last snapshot (HEAD) instead of the original checkout.
# On failure it prints the rejected hunks ("Hunk #N FAILED") so a patch that
# does not apply can be adapted to the target tree without a local repro.
# Set PATCH_LOG=full to also dump the entire patch output.
set -uo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
kernel="${1:?kernel dir required}"
patch_file="${2:?patch file required}"
name="${3:-patch}"

rollback() {
  bash "${script_dir}/kernel_rollback.sh" "${kernel}" >/dev/null 2>&1 || true
}

if ! dry_run_log="$(cd "${kernel}" && patch -p1 --forward --dry-run < "${patch_file}" 2>&1)"; then
  echo "::warning::${name} patch does not apply to this tree; feature disabled"
  echo "::group::${name} dry-run rejected hunks"
  printf '%s\n' "${dry_run_log}" | grep -E 'FAILED|can.t find file|malformed patch|Assertion failed' || true
  echo "::endgroup::"
  if [ "${PATCH_LOG:-}" = "full" ]; then
    echo "::group::${name} full dry-run output"
    printf '%s\n' "${dry_run_log}"
    echo "::endgroup::"
  fi
  rollback
  exit 1
fi

if ! apply_log="$(cd "${kernel}" && patch -p1 --forward < "${patch_file}" 2>&1)"; then
  echo "::warning::${name} patch failed while applying; feature disabled"
  echo "::group::${name} apply failure output"
  printf '%s\n' "${apply_log}" | tail -n 60
  echo "::endgroup::"
  rollback
  exit 1
fi

if (cd "${kernel}" && find . -name '*.rej' -print -quit | grep -q .); then
  echo "::warning::${name} patch left .rej files; feature disabled"
  rollback
  exit 1
fi

echo "${name} patch applied"
