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

if [ "${module%/}" = modules/cloudflare ]; then
  python3 "$root/scripts/tests/run_cloudflare_suite.py" --terraform "$terraform" --module .
else
  "$terraform" test -test-directory=test-suites
fi

# Consumer roots that call the module, for what a suite inside the module cannot show (for example
# that a root may output the whole module object). Each has its own test-suites/ and is planned with mocks.
for dir in test-roots/*/; do
  [ -d "$dir" ] || continue
  "$terraform" -chdir="$dir" init -backend=false -input=false
  "$terraform" -chdir="$dir" test -test-directory=test-suites
done
