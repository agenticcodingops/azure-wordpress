#!/usr/bin/env bash
# Run one module's committed plan-only suite. Both Validate jobs call this, so they cannot drift.
# Usage: run_module_suite.sh modules/<name>   (after terraform init -backend=false in that module)
# TERRAFORM selects the binary; the default is the terraform on PATH.
set -euo pipefail

module=${1:?usage: run_module_suite.sh modules/<name>}
terraform=${TERRAFORM:-terraform}
# The script changes directory below, so make a relative path to the binary absolute first.
case $terraform in
  /* | [A-Za-z]:*) ;;
  */*) terraform=$PWD/$terraform ;;
esac
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$root/$module"

# Every module has a suite; a missing or mistyped path must fail.
compgen -G 'test-suites/*.tftest.hcl' > /dev/null || { echo "Missing module test suite: $module" >&2; exit 1; }

# Consumer roots that call the module, for what a suite inside the module cannot show (for example
# that a root may output the whole module object). Each has its own test-suites/ and is planned with mocks.
# The folder is hidden so that Checkov, which skips hidden folders, does not scan the module a second time through it.
shopt -s nullglob
roots=(.test-roots/*/)
shopt -u nullglob
# A renamed folder would leave nothing to run and still pass, so name the modules that must have a root.
case ${module%/} in
  modules/wordpress-site)
    [ "${#roots[@]}" -gt 0 ] || { echo "Missing consumer test root: $module/.test-roots/" >&2; exit 1; }
    ;;
esac
# terraform test passes with "0 passed" when its test directory is missing or empty.
for dir in "${roots[@]}"; do
  compgen -G "${dir}test-suites/*.tftest.hcl" > /dev/null || { echo "Missing test suite: $module/$dir" >&2; exit 1; }
done

case ${module%/} in
  modules/cloudflare|examples/basic-site|examples/multi-site)
    python3 "$root/scripts/tests/run_cloudflare_suite.py" --terraform "$terraform" --module .
    ;;
  *) "$terraform" test -test-directory=test-suites ;;
esac

# Start each root without an old provider lock, as CI does, and leave nothing behind.
clean_roots() {
  local dir
  for dir in "${roots[@]}"; do rm -rf "${dir}.terraform" "${dir}.terraform.lock.hcl"; done
}
trap clean_roots EXIT
clean_roots
for dir in "${roots[@]}"; do
  # terraform fmt -recursive skips hidden folders, so the Format Check job does not see these files.
  "$terraform" fmt -check -diff -recursive "$dir"
  "$terraform" -chdir="$dir" init -backend=false -input=false
  "$terraform" -chdir="$dir" test -test-directory=test-suites
done
