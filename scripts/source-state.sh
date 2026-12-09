#!/usr/bin/env bash
# Gibt den Stand aller Quellen aus: je Quell-Repo den aktuellen Commit, dazu einen Fingerabdruck
# der Bauskripte dieses Repos. Der Bau vergleicht die Ausgabe mit der zuletzt veröffentlichten
# (state.txt im Release) und baut nur, wenn sich etwas geändert hat.
set -euo pipefail
root="$(cd "$(dirname "$(realpath "$0")")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

head_of() {  # <Adresse> <Branch oder leer>
  local sha
  if [[ -n "$2" ]]; then sha="$(git ls-remote "$1" "refs/heads/$2" | cut -f1)"
  else sha="$(git ls-remote "$1" HEAD | cut -f1)"; fi
  [[ -n "$sha" ]] || { echo "Stand von $1 (${2:-HEAD}) nicht ermittelbar" >&2; exit 1; }
  printf '%s' "$sha"
}

n=0
{
  while read -r url branch dir; do
    n=$((n + 1))
    echo "quelle $url $branch $(head_of "$url" "$branch")"
    git clone -q --depth 1 --branch "$branch" "$url" "$tmp/src$n"
    # Quelltext-Repos, die die PKGBUILDs selbst holen
    grep -hoE "git\+https://[^\"' )]+" "$tmp/src$n/$dir"/*/PKGBUILD 2>/dev/null | sort -u | while read -r ref; do
      u="${ref#git+}"; b=""
      [[ "$u" == *"#branch="* ]] && b="${u##*#branch=}"
      u="${u%%#*}"
      echo "quelle $u ${b:--} $(head_of "$u" "$b")"
    done
  done < <(grep -vE '^[[:space:]]*(#|$)' "$root/sources.conf")
} | sort -u
echo "bauskripte $(cat "$root/scripts/build.sh" "$root/scripts/source-state.sh" "$root/scripts/test-repo.sh" "$root/sources.conf" "$root/.github/workflows/build.yml" | sha256sum | cut -c1-16)"
