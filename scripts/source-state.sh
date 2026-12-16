#!/usr/bin/env bash
# Gibt den Stand aller Quellen aus: je Quell-Repo den aktuellen Commit, dazu einen Fingerabdruck
# der Bauskripte dieses Repos. Der Bau vergleicht die Ausgabe mit der zuletzt veröffentlichten
# (state.txt im Release) und baut nur, wenn sich etwas geändert hat.
set -euo pipefail
root="$(cd "$(dirname "$(realpath "$0")")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# shellcheck disable=SC1091
. "$root/scripts/lib-arch.sh"        # nur für die Adresse der Arch-Paketquellen

head_of() {  # <Adresse> <Branch oder leer> [tag]
  local sha
  if [[ "${3:-}" == tag ]]; then sha="$(git ls-remote "$1" "refs/tags/$2" | cut -f1)"
  elif [[ -n "$2" ]]; then sha="$(git ls-remote "$1" "refs/heads/$2" | cut -f1)"
  else sha="$(git ls-remote "$1" HEAD | cut -f1)"; fi
  [[ -n "$sha" ]] || { echo "Stand von $1 (${2:-HEAD}) nicht ermittelbar" >&2; exit 1; }
  printf '%s' "$sha"
}

# Version eines Systempakets in den Paketquellen, gegen die gebaut wird (ohne Paket-Zähler: 6.12.1).
# Gelesen wird die Paketliste der Quelle; pacman braucht es dafür nicht.
repo_version() {  # <Paket>
  local r db entry
  for r in "${ARCH_REPOS[@]}"; do
    db="$tmp/$r.db"
    [[ -f "$db" ]] || curl -fsSL --retry 3 --retry-delay 5 "$ARCH_MIRROR/$r/os/x86_64/$r.db" -o "$db" \
      || { echo "Paketliste $r nicht ladbar" >&2; exit 1; }
    entry="$(tar -tf "$db" | grep -E "^${1//./\\.}-[^-/]+-[^-/]+/\$" | head -n 1 || true)"
    if [[ -n "$entry" ]]; then
      entry="${entry%/}"; entry="${entry#"$1"-}"; entry="${entry%-*}"
      printf '%s' "${entry#*:}"
      return 0
    fi
  done
  echo "Paket $1 in den Arch-Paketquellen nicht gefunden" >&2; exit 1
}

n=0
{
  while read -r url branch dir; do
    n=$((n + 1))
    sha="$(head_of "$url" "$branch")" || exit 1
    echo "quelle $url $branch $sha"
    git clone -q --depth 1 --branch "$branch" "$url" "$tmp/src$n"
    # Quelltext-Repos, die die PKGBUILDs selbst holen
    # (feste Marken – #tag=… – zählen mit ihrem Commit; der PKGBUILD nennt die Marke über seine Version)
    { grep -hoE "git\+https://[^\"' )]+" "$tmp/src$n/$dir"/*/PKGBUILD 2>/dev/null || true; } | sort -u | while read -r ref; do
      u="${ref#git+}"; b=""; kind=""
      [[ "$u" == *"#branch="* ]] && b="${u##*#branch=}"
      if [[ "$u" == *"#tag="* ]]; then
        b="${u##*#tag=}"; kind=tag
        # Variablen im PKGBUILD (${pkgver}) lassen sich hier nicht auflösen: Die Marke steht dann
        # schon über den Commit des Quell-Repos fest (der PKGBUILD liegt in diesem Repo).
        [[ "$b" == *'$'* ]] && continue
      fi
      u="${u%%#*}"
      [[ "$u" == *'$'* ]] && continue
      sha="$(head_of "$u" "$b" "$kind")" || exit 1
      echo "quelle $u ${b:--} $sha"
    done
    # Systempakete, bei deren neuer Version ein Paket neu gebaut werden muss. Der PKGBUILD nennt
    # sie in einer Zeile "# MikOS-Neubau-bei: <Paket>" (Vela: Qt, wegen der internen Schnittstellen).
    { grep -hE '^#[[:space:]]*MikOS-Neubau-bei:' "$tmp/src$n/$dir"/*/PKGBUILD 2>/dev/null || true; } \
      | sed -E 's/^#[[:space:]]*MikOS-Neubau-bei:[[:space:]]*//' | tr -s ' ,' '\n\n' | { grep -E '^[A-Za-z0-9@._+-]+$' || true; } | sort -u \
      | while read -r pkg; do
        ver="$(repo_version "$pkg")" || exit 1
        echo "paket $pkg $ver"
      done
  done < <(grep -vE '^[[:space:]]*(#|$)' "$root/sources.conf")
} | sort -u
# Eigene Bauanleitungen in diesem Repo (pakete/README.md): Fingerabdruck aller Dateien
echo "pakete $(cd "$root" && find pakete -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum | cut -c1-16)"
echo "bauskripte $(cat "$root/scripts/build.sh" "$root/scripts/source-state.sh" "$root/scripts/test-repo.sh" "$root/scripts/vorstufe.sh" "$root/scripts/promote.sh" "$root/scripts/lib-arch.sh" "$root/sources.conf" "$root/.github/workflows/build.yml" | sha256sum | cut -c1-16)"
