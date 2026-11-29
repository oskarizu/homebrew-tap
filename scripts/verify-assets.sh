#!/usr/bin/env bash
# Independently verify the release assets a formula points at.
#
# Usage: scripts/verify-assets.sh Formula/git-nav.rb
#
# Checks, failing closed on anything unexpected:
#   1. the formula has exactly 4 `url "..."` / `sha256 "..."` pairs, strictly
#      alternating, one per supported target;
#   2. every URL is exactly
#      https://github.com/oskarizu/git-nav-rs/releases/download/vX.Y.Z/git-nav-X.Y.Z-<target>.tar.gz
#      with one shared stable version (an explicit `version "..."` line, if
#      present, must match);
#   3. the whole formula is byte-identical to scripts/git-nav.rb.in rendered
#      with that version and those shas (the same render bump-formula.sh
#      uses), so nothing else can be added or changed;
#   4. each tarball downloads, its sha256 equals the formula's, and
#      `gh attestation verify` passes for the release workflow and tag.
#
# Downloaded files are only hashed and passed to `gh attestation verify`;
# they are never extracted or executed. Needs: gh (authenticated via GH_TOKEN
# or `gh auth login`), curl, and shasum or sha256sum.
set -euo pipefail

script_dir="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

die() {
  printf 'verify-assets: error: %s\n' "$*" >&2
  exit 1
}

# shellcheck source-path=SCRIPTDIR source=render-lib.sh
source "${script_dir}/render-lib.sh"

[[ $# -eq 1 ]] || die "usage: $0 <formula-file>"
formula="$1"
[[ -f "$formula" && -r "$formula" ]] || die "cannot read formula: $formula"
command -v gh >/dev/null 2>&1 || die "gh not found"
command -v curl >/dev/null 2>&1 || die "curl not found"

# --- Parse the formula (strict; no Ruby is evaluated) -----------------------
urls=()
shas=()
expect="url"
explicit_version=""
lineno=0
url_re='^[[:space:]]*url[[:space:]]+"([^"]*)"[[:space:]]*$'
sha_re='^[[:space:]]*sha256[[:space:]]+"([^"]*)"[[:space:]]*$'
ver_re='^[[:space:]]*version[[:space:]]+"([^"]*)"[[:space:]]*$'
while IFS= read -r line || [[ -n "$line" ]]; do
  lineno=$((lineno + 1))
  if [[ "$line" =~ ^[[:space:]]*url[[:space:]]+\" ]]; then
    [[ "$line" =~ $url_re ]] || die "line $lineno: malformed url line"
    [[ "$expect" == "url" ]] || die "line $lineno: url where a sha256 was expected"
    urls+=("${BASH_REMATCH[1]}")
    expect="sha"
  elif [[ "$line" =~ ^[[:space:]]*sha256[[:space:]] ]]; then
    [[ "$line" =~ $sha_re ]] || die "line $lineno: malformed sha256 line"
    sha_val="${BASH_REMATCH[1]}"
    [[ "$expect" == "sha" ]] || die "line $lineno: sha256 without a preceding url"
    [[ "$sha_val" =~ ^[0-9a-f]{64}$ ]] \
      || die "line $lineno: sha256 is not 64 lowercase hex characters"
    shas+=("$sha_val")
    expect="url"
  elif [[ "$line" =~ ^[[:space:]]*version[[:space:]] ]]; then
    [[ "$line" =~ $ver_re ]] || die "line $lineno: malformed version line"
    [[ -z "$explicit_version" ]] || die "line $lineno: more than one version line"
    explicit_version="${BASH_REMATCH[1]}"
  fi
done <"$formula"

[[ "$expect" == "url" ]] || die "trailing url without a sha256"
[[ "${#urls[@]}" -eq "${#TARGETS[@]}" ]] \
  || die "expected exactly ${#TARGETS[@]} url/sha256 pairs, found ${#urls[@]}"
[[ "${#shas[@]}" -eq "${#TARGETS[@]}" ]] \
  || die "expected exactly ${#TARGETS[@]} sha256 lines, found ${#shas[@]}"

# --- Derive the version from the first URL, then require exact URLs ----------
first_re="^${BASE//./\\.}/v([0-9]+\\.[0-9]+\\.[0-9]+)/"
[[ "${urls[0]}" =~ $first_re ]] \
  || die "first url is not under ${BASE}/vX.Y.Z/: ${urls[0]}"
version="${BASH_REMATCH[1]}"
if [[ -n "$explicit_version" && "$explicit_version" != "$version" ]]; then
  die "version line ($explicit_version) differs from url version ($version)"
fi

for target in "${TARGETS[@]}"; do
  want="${BASE}/v${version}/git-nav-${version}-${target}.tar.gz"
  found=0
  for u in "${urls[@]}"; do
    [[ "$u" == "$want" ]] && found=$((found + 1))
  done
  [[ "$found" -eq 1 ]] || die "expected exactly one url equal to ${want}, found ${found}"
done
# 4 urls, 4 distinct expected matches: nothing else can be present.

# --- Whole-file check: formula must equal the reviewed template, rendered -----
template="${script_dir}/git-nav.rb.in"
[[ -f "$template" ]] || die "missing template: $template"
ordered_shas=()
for target in "${TARGETS[@]}"; do
  want="${BASE}/v${version}/git-nav-${version}-${target}.tar.gz"
  for i in "${!urls[@]}"; do
    if [[ "${urls[$i]}" == "$want" ]]; then
      ordered_shas+=("${shas[$i]}")
    fi
  done
done
[[ "${#ordered_shas[@]}" -eq "${#TARGETS[@]}" ]] || die "could not map shas to targets"

workdir="$(mktemp -d)"
cleanup() { rm -rf -- "$workdir"; }
trap cleanup EXIT

render_formula "$template" "$version" "${ordered_shas[@]}" >"${workdir}/expected.rb"
cmp -s -- "${workdir}/expected.rb" "$formula" \
  || die "formula differs from scripts/git-nav.rb.in rendered for ${version} (diff -u it against the template)"

# --- Download, hash, attest ---------------------------------------------------
printf 'Verifying git-nav %s (%s)\n' "$version" "$formula"
for i in "${!urls[@]}"; do
  url="${urls[$i]}"
  want_sha="${shas[$i]}"
  name="${url##*/}"
  file="${workdir}/${name}"

  curl --proto '=https' --tlsv1.2 --fail --silent --show-error --location \
    --max-filesize 104857600 --output "$file" -- "$url" \
    || die "download failed: $url"

  got_sha="$(sha256_of "$file")"
  [[ "$got_sha" == "$want_sha" ]] \
    || die "sha256 mismatch for ${name}: formula ${want_sha}, download ${got_sha}"

  gh attestation verify "$file" \
    --repo "$REPO" \
    --signer-workflow "$SIGNER_WORKFLOW" \
    --source-ref "refs/tags/v${version}" \
    --deny-self-hosted-runners >/dev/null \
    || die "attestation verification failed for ${name}"

  printf 'ok  %s  sha256 + attestation\n' "$name"
done
printf 'All %d assets verified.\n' "${#urls[@]}"
