# shellcheck shell=bash disable=SC2034
# Shared helpers for bump-formula.sh and verify-assets.sh. Source, do not run.
# The sourcing script must define die() first. Both scripts render the formula
# through render_formula, so their output is identical by construction.

readonly REPO="oskarizu/git-nav-rs"
readonly SIGNER_WORKFLOW="oskarizu/git-nav-rs/.github/workflows/release.yml"
readonly BASE="https://github.com/${REPO}/releases/download"
readonly TARGETS=(
  aarch64-apple-darwin
  x86_64-apple-darwin
  aarch64-unknown-linux-gnu
  x86_64-unknown-linux-gnu
)

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum -- "$1" | cut -d' ' -f1
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 -- "$1" | cut -d' ' -f1
  else
    die "neither sha256sum nor shasum found"
  fi
}

# render_formula TEMPLATE VERSION SHA...
# SHA arguments are given in TARGETS order. Prints the formula to stdout.
# Plain string substitution only; nothing is evaluated.
render_formula() {
  local template="$1" version="$2"
  shift 2
  local shas=("$@")
  [[ -f "$template" ]] || die "missing template: $template"
  [[ ${#shas[@]} -eq ${#TARGETS[@]} ]] || die "render_formula: expected ${#TARGETS[@]} sha256 values"
  # Validate here too, not only in the callers: the substitutions below are
  # unquoted (quoting the replacement inserts literal quotes on bash 3.2), so
  # values must never contain & or \ (bash 5.2 patsub_replacement).
  [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "render_formula: bad version"
  local s
  for s in "${shas[@]}"; do
    [[ "$s" =~ ^[0-9a-f]{64}$ ]] || die "render_formula: bad sha256"
  done
  local content placeholder i
  content="$(cat -- "$template")"
  content="${content//@VERSION@/$version}"
  for i in "${!TARGETS[@]}"; do
    placeholder="@SHA_$(printf '%s' "${TARGETS[$i]}" | tr '[:lower:]-' '[:upper:]_')@"
    [[ "$content" == *"$placeholder"* ]] || die "template lacks ${placeholder}"
    content="${content//"$placeholder"/${shas[$i]}}"
  done
  [[ "$content" != *@*@* ]] || die "unreplaced placeholder left in template"
  printf '%s\n' "$content"
}
