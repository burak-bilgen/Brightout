#!/usr/bin/env bash
# Publishes site/ to https://burak-bilgen.github.io/Brightout/ through the public repo
# burak-bilgen/burak-bilgen.github.io. Copies the brand fonts, then pushes Brightout-src/;
# that repo's Pages workflow builds it into /Brightout/.
set -euo pipefail
cd "$(dirname "$0")/.."
PUBLIC_REPO="burak-bilgen/burak-bilgen.github.io"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

gh repo clone "$PUBLIC_REPO" "$work/repo" -- -q
rm -rf "$work/repo/Brightout-src"
cp -R site "$work/repo/Brightout-src"
mkdir -p "$work/repo/Brightout-src/assets/fonts"
cp Brightout/Resources/Fonts/*.ttf Brightout/Resources/Fonts/OFL-*.txt "$work/repo/Brightout-src/assets/fonts/"

cd "$work/repo"
git add -A
if git diff --cached --quiet; then echo "Site unchanged."; exit 0; fi
git commit -q -m "Brightout site from $(git -C "$OLDPWD" rev-parse --short HEAD)"
git push -q
echo "Pushed. Live in a minute at https://burak-bilgen.github.io/Brightout/"
