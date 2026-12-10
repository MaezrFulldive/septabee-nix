#!/usr/bin/env bash
# Moves the pins to the newest upstream versions.
#
#   scripts/update.sh septabee   sources.json: the newest Septabee build, from
#                                https://septabee.nekoweb.org/latest
#   scripts/update.sh nixpkgs    nixpkgs.json: the newest commit of its branch
#
# Prints one line saying what changed (nothing if nothing did), for the
# commit message.  Needs curl, jq, git and nix.
set -euo pipefail
cd "$(dirname "$0")/.."

latest_url=https://septabee.nekoweb.org/latest

sri() { # base32 sha256 -> sha256-...
  nix --extra-experimental-features nix-command hash convert --hash-algo sha256 --to sri "$1"
}

update_septabee() {
  local latest version channel old_version new tmp variant url old_url hash
  latest=$(curl -fsSL --retry 3 -H 'Cache-Control: no-cache' "$latest_url")
  # first line: "<version> <channel>", e.g. "B35 TEST"
  read -r version channel _ <<< "$(head -n 1 <<< "$latest")"
  [[ $version =~ ^[A-Za-z0-9._-]+$ ]] || { echo "unexpected first line in $latest_url: $(head -n 1 <<< "$latest")" >&2; exit 1; }

  old_version=$(jq -r .version sources.json)
  new=$(jq -n --arg version "$version" --arg channel "${channel:-}" '{$version, $channel, variants: {}}')
  for variant in linux linux-offline; do
    url=$(awk -v v="$variant" '$1 == v { print $2 }' <<< "$latest")
    [[ $url =~ ^https://[^[:space:]]+\.7z$ ]] || { echo "no $variant build in $latest_url" >&2; exit 1; }
    old_url=$(jq -r --arg v "$variant" '.variants[$v].url // ""' sources.json)
    if [[ $url == "$old_url" ]]; then
      hash=$(jq -r --arg v "$variant" '.variants[$v].hash' sources.json)
    else
      hash=$(sri "$(nix-prefetch-url --type sha256 "$url" 2>/dev/null | tail -n 1)")
    fi
    new=$(jq --arg v "$variant" --arg url "$url" --arg hash "$hash" '.variants[$v] = {$url, $hash}' <<< "$new")
  done

  tmp=$(mktemp)
  jq . <<< "$new" > "$tmp"
  if cmp -s "$tmp" sources.json; then rm -f "$tmp"; return; fi
  mv "$tmp" sources.json
  echo "septabee: $old_version -> $version ${channel:-}"
}

update_nixpkgs() {
  local url branch old rev sha256
  url=$(jq -r .url nixpkgs.json)
  branch=$(jq -r .branch nixpkgs.json)
  old=$(jq -r .rev nixpkgs.json)
  rev=$(git ls-remote "$url" "refs/heads/$branch" | cut -f1)
  [[ -n $rev ]] || { echo "no branch $branch in $url" >&2; exit 1; }
  [[ $rev == "$old" ]] && return
  sha256=$(nix-prefetch-url --unpack --type sha256 "$url/archive/$rev.tar.gz" 2>/dev/null | tail -n 1)
  jq -n --arg url "$url" --arg branch "$branch" --arg rev "$rev" --arg sha256 "$sha256" \
    '{$url, $branch, $rev, $sha256}' > nixpkgs.json
  echo "nixpkgs ($branch): ${old:0:12} -> ${rev:0:12} ($url/compare/$old...$rev)"
}

case "${1:-}" in
  septabee) update_septabee ;;
  nixpkgs) update_nixpkgs ;;
  *) echo "usage: $0 septabee|nixpkgs" >&2; exit 2 ;;
esac
