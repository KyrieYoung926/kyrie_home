#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

case "${1:-}" in
  ""|--build-only) ;;
  *) echo "Usage: $0 [--build-only]" >&2; exit 2 ;;
esac
build_env=$(git config --local --get homepage.buildEnv || true)
if [[ -n "$build_env" ]]; then source "$build_env"; fi

scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
mkdir "$scratch/source"
git archive HEAD | tar -xf - -C "$scratch/source"
site="$scratch/site"
(
  cd "$scratch/source"
  export BUNDLE_FROZEN=true
  bundle check || bundle install
  bash bin/build-site.sh --destination "$site"
)
pdf_path=assets/pdf/CV1101.pdf
cmp "$scratch/source/$pdf_path" "$site/$pdf_path"
# Compare each publication title on both pages using the theme's title markup.
titles() {
  python3 -c 'import re,sys,html
items=re.findall(r"""<div class="title">(.+?)</div>""",sys.stdin.read(),re.S)
if not items: sys.exit("No publication titles found")
for item in items: print(html.unescape(item).strip())'
}
titles < "$site/publications/index.html" > "$scratch/expected"
titles < "$site/index.html" > "$scratch/home-titles"
cmp "$scratch/expected" "$scratch/home-titles"
if [[ ${1:-} == --build-only ]]; then echo "Local build verified."; exit 0; fi

bash bin/publish-deploy.sh "$site"
base=https://kyrielab.com
fetch() { curl --fail --silent --show-error --location --max-time 12 "$base/$1"; }
verify_live() {
  local page
  for page in '' publications/; do
    fetch "$page" | titles > "$scratch/live-titles" || return 1
    cmp -s "$scratch/expected" "$scratch/live-titles" || return 1
  done
  fetch "$pdf_path" > "$scratch/live.pdf" && cmp -s "$site/$pdf_path" "$scratch/live.pdf"
}
for ((attempt=1; attempt<=36; attempt++)); do
  if verify_live; then echo "Verified publication titles and CV at $base"; exit 0; fi
  sleep 5
done
echo "Pushed deploy; the live publications or CV could not be verified." >&2
exit 1
