#!/usr/bin/env bash
# Publishes the captures named in a QA report on a dedicated branch, so the report
# posted on the PR shows them inline (GitHub has no API to attach an image to a comment).
#   - only png, jpg and gif files that report.md names are published;
#   - x.gif is made from x.webm (Playwright video) when the report names x.gif;
#   - the branch is one parentless commit, rewritten each time: folders older than
#     RETENTION_DAYS are dropped and really leave the branch, which never grows forever.
# A publishing problem is a warning, never a failure: it says nothing about the QA verdict.
#
# Usage: publish-evidence.sh <evidence dir holding report.md>
# Env: REMOTE_URL, FOLDER (yyyymmdd-<run>-<attempt>), BRANCH, RETENTION_DAYS (default 30).
set -uo pipefail

src=${1:?evidence directory}
branch=${BRANCH:-agentic-qa-evidence}
days=${RETENTION_DAYS:-30}
max_bytes=$((10 * 1024 * 1024))

warn() { echo "::warning title=QA captures::$1"; }
give_up() { warn "$1"; exit 0; }

[[ "$FOLDER" =~ ^[0-9]{8}-[A-Za-z0-9-]+$ ]] || give_up "Invalid folder name."
[[ "$days" =~ ^[0-9]+$ ]] || give_up "Invalid retention: $days."
[ -f "$src/report.md" ] || give_up "No QA report, no capture to publish."

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/out"

names=$(grep -oE "$FOLDER/[A-Za-z0-9._-]+\.(png|jpe?g|gif)" "$src/report.md" | sed 's|.*/||' | sort -u)
[ -n "$names" ] || { echo "The report shows no capture."; exit 0; }

for name in $names; do
  file="$src/$name"
  video="$src/${name%.gif}.webm"
  if [ ! -f "$file" ] && [ "$name" != "${name%.gif}" ] && [ -f "$video" ]; then
    file="$work/$name"
    ffmpeg -nostdin -v error -y -t 20 -i "$video" \
      -vf "fps=8,scale='min(800,iw)':-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=128[p];[b][p]paletteuse=dither=bayer" \
      "$file" || { warn "Cannot convert ${name%.gif}.webm to GIF."; continue; }
  fi
  if [ ! -f "$file" ] || [ -L "$file" ]; then warn "The report shows $name, but this file was not saved."; continue; fi
  if [ "$(wc -c < "$file")" -gt "$max_bytes" ]; then warn "$name is over 10 MB: see the run artifact."; continue; fi
  cp "$file" "$work/out/$name"
done
[ -n "$(ls -A "$work/out")" ] || give_up "No capture could be published."

cutoff=$(date -u -d "$days days ago" +%Y%m%d)
git init -q "$work/repo" && cd "$work/repo" || give_up "git init failed."
git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
git config core.autocrlf false
git remote add origin "$REMOTE_URL"

# Another QA run may publish at the same time: the lease refuses the push, start again from its state.
for attempt in 1 2 3 4 5; do
  git read-tree --empty
  if ! head=$(git ls-remote origin "refs/heads/$branch" | cut -f1); then give_up "Cannot read the repository."; fi
  if [ -n "$head" ]; then
    git fetch -q --depth 1 origin "refs/heads/$branch" || { sleep "$attempt"; continue; }
    head=$(git rev-parse FETCH_HEAD)
    git read-tree "$head"
    for old in $(git ls-tree -d --name-only "$head"); do
      day=${old%%-*}
      if [[ "$day" =~ ^[0-9]{8}$ ]] && [ "$day" -lt "$cutoff" ]; then git rm -rq --cached "$old"; fi
    done
  fi
  for file in "$work"/out/*; do
    blob=$(git hash-object -w "$file")
    git update-index --add --cacheinfo "100644,$blob,$FOLDER/$(basename "$file")"
  done
  commit=$(git commit-tree "$(git write-tree)" -m "QA captures [skip ci]")
  if git push -q --force-with-lease="refs/heads/$branch:$head" origin "$commit:refs/heads/$branch"; then
    echo "Published $(ls "$work/out" | wc -l | tr -d ' ') capture(s) in $branch/$FOLDER."
    exit 0
  fi
  sleep "$attempt"
done
give_up "Cannot push to the $branch branch, so the images of the report are broken (they are in the run artifact). The calling job needs 'permissions: contents: write', and no ruleset may block force pushes on this branch."
