#!/usr/bin/env bash

# This file was generated with machine assistance is marked with CCO. See LICENSE for more details

# add-ldraw-update.sh [-n] [-d DATE] ARCHIVE [REPO_DIR]
#
# Applies one parts update (lcadYYRR.zip or .exe) on top of the existing
# history, using the same normalization and rules as build-ldraw-history.sh:
# commits "Release YYYY-RR" and tags it YYYY-RR.
#
#   -n        dry run: show what would change, then undo it (no commit, no tag)
#   -d DATE   commit date (anything git accepts); default is the newest
#             file mtime in the archive
#   REPO_DIR  defaults to the repo this script lives in (the parent of scripts/)
set -euo pipefail

usage() { echo "usage: $0 [-n] [-d DATE] ARCHIVE [REPO_DIR]" >&2; exit 2; }
fail()  { echo "FAIL: $*" >&2; exit 1; }

dry=0; date=""
while getopts ":nd:" opt; do
  case $opt in
    n) dry=1 ;;
    d) date=$OPTARG ;;
    *) usage ;;
  esac
done
shift $((OPTIND - 1))

SCRIPT_DIR=$(dirname "$(realpath "${BASH_SOURCE[0]}")")
FILE=${1:-}; [[ -n $FILE ]] || usage
REPO=$(realpath "${2:-$SCRIPT_DIR/..}")
LIBDIR="$REPO/ldraw"
BUILD=$(dirname "$REPO")/ldraw-build    # mapping log lives outside the repo, as in the history build

source "$SCRIPT_DIR/ldraw-common.sh"

SZ=$(command -v 7zz || command -v 7z || true)
[[ -n $SZ ]] || fail "need 7zip (apt install 7zip)"

# ---- preconditions ---------------------------------------------------------
[[ -f $FILE ]] || fail "no such file: $FILE"
[[ -d $REPO/.git ]] || fail "$REPO is not a git repository"
[[ -d $LIBDIR ]] || fail "$LIBDIR does not exist; build the history first"
[[ -z $(git -C "$REPO" status --porcelain -- ldraw) ]] \
  || fail "uncommitted changes under ldraw/; commit or stash them first"

# ---- release name -> tag ---------------------------------------------------
b=$(basename "${FILE,,}"); name=${b%.*}
[[ $name =~ ^lcad[0-9]{4}$ ]] || fail "archive must be named lcadYYRR.zip/.exe, got $(basename "$FILE")"
yy=${name:4:2}; rr=${name:6:2}
year=$(( 10#$yy >= 90 ? 1900 + 10#$yy : 2000 + 10#$yy ))
key=$(( year * 100 + 10#$rr ))
tag=$(printf '%04d-%02d' "$year" "$((10#$rr))")

git -C "$REPO" rev-parse -q --verify "refs/tags/$tag" >/dev/null && fail "tag $tag already exists"

# must be newer than the latest release tag; warn on a gap within the year
last=$(git -C "$REPO" tag -l '[0-9][0-9][0-9][0-9]-[0-9][0-9]' | sort | tail -1)
if [[ -n $last ]]; then
  last_key=$(( 10#${last:0:4} * 100 + 10#${last:5:2} ))
  (( key > last_key )) || fail "$tag is not newer than the latest release $last"
  if (( key / 100 == last_key / 100 && key - last_key != 1 )); then
    echo "WARN: gap between $last and $tag" >&2
  fi
fi

echo "=== $name -> $tag ($(basename "$FILE"))"

# 1. integrity test
"$SZ" t "$FILE" >/dev/null || fail "integrity test for $FILE"

# 2. collisions after normalization, checked on the archive listing
dups=$("$SZ" l -slt "$FILE" \
       | awk '/^Path = /{p=substr($0,8)} /^Folder = /{ if ($3=="-") print p }' \
       | tr '\\' '/' \
       | sed -E 's#^[Ll][Dd][Rr][Aa][Ww]/##' \
       | norm_rel | sort | uniq -d)
[[ -z $dups ]] || fail "path collisions after normalization in $FILE:"$'\n'"$dups"

# 3. extract to scratch (removed on exit)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
"$SZ" x -y -o"$tmp" "$FILE" >/dev/null

# 4. find the library root: a top-level ldraw dir (any case), else the archive top level
shopt -s nullglob dotglob
top=("$tmp"/*)
shopt -u nullglob dotglob
root=""; extras=()
for t in "${top[@]}"; do
  if [[ -d $t && ${t##*/} == [Ll][Dd][Rr][Aa][Ww] ]]; then root=$t
  else extras+=("${t##*/}"); fi
done
if [[ -n $root ]]; then
  (( ${#extras[@]} == 0 )) || fail "$name has ldraw/ plus other top-level entries: ${extras[*]}"
  layout="ldraw/"
else
  root=$tmp
  layout="flat (no ldraw/ dir)"
fi
echo "    layout: $layout"

# 5a. record original -> normalized mapping
mapping=()
while IFS= read -r -d '' f; do
  rel=${f#"$root"/}
  nrel=$(printf '%s\n' "$rel" | norm_rel)
  [[ $rel == "$nrel" ]] || mapping+=("$name"$'\t'"$rel"$'\t'"$nrel")
done < <(find "$root" -type f -print0)

# 5b. lowercase every directory name, deepest first
while IFS= read -r -d '' d; do
  base=${d##*/}; lower=${base,,}
  if [[ $base != "$lower" ]]; then
    dest="${d%/*}/$lower"
    [[ ! -e $dest ]] || fail "directory rename collision $d -> $dest"
    mv -- "$d" "$dest"
  fi
done < <(find "$root" -mindepth 1 -depth -type d -print0)

# 5c. files: rename anything that differs from its normalized path
while IFS= read -r -d '' f; do
  rel=${f#"$root"/}
  nrel=$(printf '%s\n' "$rel" | norm_rel)
  if [[ $rel != "$nrel" ]]; then
    [[ ! -e $root/$nrel ]] || fail "file rename collision $rel -> $nrel"
    mv -- "$f" "$root/$nrel"
  fi
done < <(find "$root" -type f -print0)

# 6. commit date: -d, else newest mtime in the archive (taken before copying)
if [[ -z $date ]]; then
  epoch=$(find "$root" -type f -printf '%T@\n' | sort -n | tail -1 | cut -d. -f1)
  date="@$epoch +0000"
fi

# 7. overlay onto the library and stage it
cp -a "$root"/. "$LIBDIR"/
git -C "$REPO" add -A -- ldraw

# undo the overlay if anything below fails, or after a dry run
undo() { git -C "$REPO" reset -q -- ldraw; git -C "$REPO" checkout -q -- ldraw; git -C "$REPO" clean -fdq -- ldraw; }
committed=0
trap 'rc=$?; (( committed )) || undo; rm -rf "$tmp"; exit $rc' EXIT

# 8. updates never delete files
deleted=$(git -C "$REPO" diff --cached --name-only --diff-filter=D)
[[ -z $deleted ]] || fail "$name would delete files: $deleted"

# 9. no two tracked paths may differ only by case
clash=$(git -C "$REPO" ls-files | awk '{ k=tolower($0); c[k]++; a[k]=a[k] "\n  " $0 }
                                        END { for (k in c) if (c[k]>1) print a[k] }')
[[ -z $clash ]] || fail "$name leaves case-variant paths in the repo: $clash"

if git -C "$REPO" diff --cached --quiet; then
  echo "WARN: $name produced no changes; nothing committed" >&2
  exit 0
fi

added=$(git -C "$REPO" diff --cached --name-only --diff-filter=A | wc -l)
modified=$(git -C "$REPO" diff --cached --name-only --diff-filter=M | wc -l)
echo "    added: $added, modified: $modified, date: $date"

if (( dry )); then
  git -C "$REPO" diff --cached --stat | tail -1
  (( ${#mapping[@]} == 0 )) || printf '    renamed: %s\n' "${mapping[@]#*$'\t'}"
  echo "Dry run: changes undone, nothing committed."
  exit 0
fi

GIT_AUTHOR_DATE=$date GIT_COMMITTER_DATE=$date \
  git -C "$REPO" commit -q -m "Release $tag" \
    -m "Source: $(basename "$FILE"). Layout: $layout. Added: $added, modified: $modified, deleted: 0."
committed=1
git -C "$REPO" tag "$tag"

if (( ${#mapping[@]} )); then
  mkdir -p "$BUILD"
  printf '%s\n' "${mapping[@]}" >> "$BUILD/mapping.tsv"
fi
echo "Committed and tagged $tag. Push with: git push origin main $tag"
