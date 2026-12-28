#!/usr/bin/env bash
# Load every module and the README's complete example with OpenTofu: init and validate only.
# No plan, no test suite and no Azure sign-in. CI runs it once for each OpenTofu version in validate.yml.
# Usage: validate_opentofu.sh   (TOFU selects the binary; the default is the tofu on PATH)
set -euo pipefail

tofu=${TOFU:-tofu}
# The script changes directory below, so make a relative path to the binary absolute first.
case $tofu in
  /* | [A-Za-z]:*) ;;
  */*) tofu=$PWD/$tofu ;;
esac
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)

# Work on a copy, so that no .terraform folder or lock file is left in the checkout or taken from it.
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
# A data folder set by the caller would be shared by every folder below and would outlive this run.
unset TF_DATA_DIR
cp -R "$root/modules" "$work/modules"
find "$work/modules" \( -name .terraform -o -name .terraform.lock.hcl \) -prune -exec rm -rf -- {} +

# Download each provider once for all folders. There is no lock file to protect here, and without
# the second setting the cache is not used when a folder has no lock file.
mkdir "$work/plugins" "$work/readme-example"
export TF_PLUGIN_CACHE_DIR="$work/plugins" TF_PLUGIN_CACHE_MAY_BREAK_DEPENDENCY_LOCK_FILE=true

# The example is the first hcl block under its README heading. Its module source is pointed at this
# checkout, so the check covers this change and does not wait for a release tag to exist.
example=$work/readme-example/main.tf
tr -d '\r' < "$root/README.md" | awk '
  /^### 1\. Copy this into `main\.tf`/ { found = 1 }
  found && /^```hcl$/ { inside = 1; next }
  inside && /^```$/ { exit }
  inside
' > "$work/example.tf"
source_re='^( *source *= *)"github\.com/agenticcodingops/azure-wordpress//modules/wordpress-site\?ref=[^"]+"$'
[ "$(grep -cE "$source_re" "$work/example.tf")" = 1 ] ||
  { echo "README.md: no complete example with one wordpress-site module source was found" >&2; exit 1; }
sed -E "s|$source_re|\\1\"../modules/wordpress-site\"|" "$work/example.tf" > "$example"

failed=()
for dir in "$work"/modules/*/ "$work/readme-example/"; do
  name=${dir#"$work"/}
  echo "== ${name%/}"
  (cd "$dir" && "$tofu" init -backend=false -input=false -no-color && "$tofu" validate -no-color) || failed+=("${name%/}")
done
if [ "${#failed[@]}" -gt 0 ]; then
  echo "Failed: ${failed[*]}" >&2
  exit 1
fi
