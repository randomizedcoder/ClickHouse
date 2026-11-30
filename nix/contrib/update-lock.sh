#!/usr/bin/env bash
# Regenerate nix/contrib/submodules.json from .gitmodules and the gitlinks
# in HEAD. Run after a submodule bump: nix run .#update-contrib-lock
#
# The lock pins each submodule by commit; ./default.nix fetches them with
# builtins.fetchGit (shallow), so no hashes are needed and the local
# checkout does not need initialised submodules.
set -euo pipefail

root=$(git rev-parse --show-toplevel)
cd "$root"
out=nix/contrib/submodules.json

{
    echo "["
    first=1
    git config -f .gitmodules --get-regexp '^submodule\..*\.path$' | sort -k2 |
    while read -r key path; do
        name=${key#submodule.}
        name=${name%.path}
        url=$(git config -f .gitmodules --get "submodule.$name.url")
        rev=$(git ls-tree HEAD "$path" | awk '$2 == "commit" { print $3 }')
        [ -n "$rev" ] || { echo "no gitlink for $path" >&2; exit 1; }
        [ "$first" -eq 1 ] || echo ","
        first=0
        printf '  { "path": "%s", "url": "%s", "rev": "%s" }' "$path" "${url%.git}" "$rev"
    done
    echo ""
    echo "]"
} > "$out"

echo "$(grep -c '"rev"' "$out") submodules -> $out"
