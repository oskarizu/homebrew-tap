#!/usr/bin/env bash
# Fail when the formula's version differs from the latest git-nav release.
#
# Usage: scripts/check-freshness.sh Formula/git-nav.rb
#
# Reads the latest non-prerelease, non-draft release of oskarizu/git-nav-rs
# through the GitHub API (needs gh, authenticated via GH_TOKEN or
# `gh auth login`). The formula version is taken from its url lines with a
# strict regex; no Ruby is evaluated. Both versions must be X.Y.Z.
set -euo pipefail

readonly REPO="oskarizu/git-nav-rs"
readonly VERSION_RE='^[0-9]+\.[0-9]+\.[0-9]+$'
readonly URL_RE='^[[:space:]]*url[[:space:]]+"https://github\.com/oskarizu/git-nav-rs/releases/download/v([0-9]+\.[0-9]+\.[0-9]+)/git-nav-[0-9]+\.[0-9]+\.[0-9]+-[a-z0-9_-]+\.tar\.gz"[[:space:]]*$'

die() {
  printf 'check-freshness: error: %s\n' "$*" >&2
  exit 1
}

[[ $# -eq 1 ]] || die "usage: $0 <formula-file>"
formula="$1"
[[ -f "$formula" && -r "$formula" ]] || die "cannot read formula: $formula"
command -v gh >/dev/null 2>&1 || die "gh not found"

# --- Formula version: every url line must agree ------------------------------
formula_version=""
count=0
while IFS= read -r line || [[ -n "$line" ]]; do
  if [[ "$line" =~ ^[[:space:]]*url[[:space:]]+\" ]]; then
    [[ "$line" =~ $URL_RE ]] || die "unrecognised url line: $line"
    count=$((count + 1))
    if [[ -z "$formula_version" ]]; then
      formula_version="${BASH_REMATCH[1]}"
    elif [[ "$formula_version" != "${BASH_REMATCH[1]}" ]]; then
      die "url lines disagree: $formula_version vs ${BASH_REMATCH[1]}"
    fi
  fi
done <"$formula"
[[ "$count" -eq 4 ]] || die "expected 4 url lines, found $count"
[[ "$formula_version" =~ $VERSION_RE ]] || die "formula version is not X.Y.Z"

# --- Latest release -----------------------------------------------------------
tag="$(gh api "repos/${REPO}/releases/latest" --jq '.tag_name')" \
  || die "could not read the latest release of ${REPO}"
[[ "$tag" =~ ^v([0-9]+\.[0-9]+\.[0-9]+)$ ]] \
  || die "latest release tag is not vX.Y.Z"
latest="${BASH_REMATCH[1]}"
[[ "$latest" =~ $VERSION_RE ]] || die "latest version is not X.Y.Z"

if [[ "$formula_version" != "$latest" ]]; then
  printf 'check-freshness: STALE: formula is %s, latest %s release is %s.\n' \
    "$formula_version" "$REPO" "$latest" >&2
  printf 'The bump goes through git-nav-rs /release step 6b (scripts/bump-formula.sh %s, then a pull request).\n' \
    "$latest" >&2
  exit 1
fi
printf 'check-freshness: ok, formula and latest release are both %s\n' "$latest"
