#!/usr/bin/env bash
# Regenerate Formula/git-nav.rb for a published git-nav release.
#
# Usage: scripts/bump-formula.sh X.Y.Z
#
# Downloads the 4 release tarballs and their .sha256 assets into a temp dir,
# hashes each tarball itself (the .sha256 must agree and name that asset),
# verifies each build attestation (release workflow, tag ref, no self-hosted
# runners), renders scripts/git-nav.rb.in with plain
# string substitution (nothing downloaded is evaluated or extracted), then
# runs scripts/verify-assets.sh on the result. The formula is only replaced
# once every check has passed. Needs: gh (authenticated), curl, shasum or
# sha256sum.
# Rendering is shared with verify-assets.sh through render-lib.sh.
set -euo pipefail

script_dir="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

die() {
  printf 'bump-formula: error: %s\n' "$*" >&2
  exit 1
}

# shellcheck source-path=SCRIPTDIR source=render-lib.sh
source "${script_dir}/render-lib.sh"

[[ $# -eq 1 ]] || die "usage: $0 X.Y.Z"
version="$1"
[[ "$version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] \
  || die "version must be a stable X.Y.Z (no leading v, no suffix): $version"

command -v gh >/dev/null 2>&1 || die "gh not found"
command -v curl >/dev/null 2>&1 || die "curl not found"
template="${script_dir}/git-nav.rb.in"
verifier="${script_dir}/verify-assets.sh"
formula="${script_dir}/../Formula/git-nav.rb"
[[ -f "$template" ]] || die "missing template: $template"
[[ -x "$verifier" ]] || die "missing or not executable: $verifier"
[[ -d "$(dirname -- "$formula")" ]] || die "missing Formula directory"

workdir="$(mktemp -d)"
cleanup() { rm -rf -- "$workdir"; }
trap cleanup EXIT

fetch() {
  curl --proto '=https' --tlsv1.2 --fail --silent --show-error --location \
    --max-filesize 104857600 --output "$2" -- "$1" \
    || die "download failed: $1"
}

shas=()
printf 'Bumping git-nav formula to %s\n' "$version"
for target in "${TARGETS[@]}"; do
  name="git-nav-${version}-${target}.tar.gz"
  fetch "${BASE}/v${version}/${name}" "${workdir}/${name}"
  fetch "${BASE}/v${version}/${name}.sha256" "${workdir}/${name}.sha256"

  # Hash the tarball ourselves; the .sha256 file must agree and name this asset.
  sha="$(sha256_of "${workdir}/${name}")"
  [[ "$sha" =~ ^[0-9a-f]{64}$ ]] || die "could not hash ${name}"
  [[ "$(grep -c '' "${workdir}/${name}.sha256")" == 1 ]] || die "malformed .sha256 for ${name}: expected exactly one line"
  file_sha="" file_name="" file_extra=""
  read -r file_sha file_name file_extra <"${workdir}/${name}.sha256" || true
  [[ -z "$file_extra" ]] || die "malformed .sha256 for ${name}"
  [[ "$file_sha" == "$sha" ]] || die "checksum mismatch for ${name}"
  [[ "${file_name#\*}" == "$name" ]] || die ".sha256 for ${name} names another file: ${file_name}"

  gh attestation verify "${workdir}/${name}" \
    --repo "$REPO" \
    --signer-workflow "$SIGNER_WORKFLOW" \
    --source-ref "refs/tags/v${version}" \
    --deny-self-hosted-runners >/dev/null \
    || die "attestation verification failed for ${name}"

  shas+=("$sha")
  printf 'ok  %s  %s\n' "$name" "$sha"
done

rendered="${workdir}/git-nav.rb"
render_formula "$template" "$version" "${shas[@]}" >"$rendered"
"$verifier" "$rendered" || die "verify-assets failed on the rendered formula"

# Replace via a temp file in the same directory so the move is atomic.
staged="$(mktemp "${formula}.XXXXXX")"
cp -- "$rendered" "$staged"
chmod 644 "$staged"
mv -- "$staged" "$formula"
printf 'Wrote Formula/git-nav.rb for %s\n' "$version"
