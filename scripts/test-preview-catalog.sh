#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
test_dir="$(mktemp -d)"
trap 'rm -f "$test_dir/test-preview-catalog" "$test_dir/test-runtime-work"; rmdir "$test_dir"' EXIT
xcrun --sdk macosx clang -std=c11 -Wall -Wextra -Werror scripts/test-runtime-work.c -o "$test_dir/test-runtime-work"
"$test_dir/test-runtime-work"
xcrun --sdk macosx clang -fobjc-arc -Wall -Wextra -Werror=return-type -framework Foundation \
  Sources/WTPreviewCatalogStore.m scripts/test-preview-catalog.m -o "$test_dir/test-preview-catalog"
"$test_dir/test-preview-catalog"
