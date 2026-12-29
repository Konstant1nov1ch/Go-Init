#!/usr/bin/env bash
set -euo pipefail

output=$(mktemp -d)
trap 'rm -rf "$output"' EXIT
registry="ghcr.io/${GITHUB_REPOSITORY,,}"
kubectl kustomize deploy/k8s |
  sed -E "s|image: go-init/(manager\|generator\|publisher\|frontend)$|image: ${registry}-\\1:${GITHUB_SHA}|" \
  > "$output/release.yaml"

git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
if [[ -n $(git ls-remote origin refs/heads/stand) ]]; then
  git fetch origin refs/heads/stand:refs/remotes/origin/stand
  git switch --force-create stand origin/stand
  if ! git merge-base --is-ancestor "$(cat revision)" "$GITHUB_SHA"; then
    echo "Stand already points to a newer or unrelated revision."
    exit 1
  fi
else
  git switch --orphan stand
fi

cp "$output/release.yaml" release.yaml
printf '%s\n' "$GITHUB_SHA" > revision
cat > kustomization.yaml <<'YAML'
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - release.yaml
YAML
git add kustomization.yaml release.yaml revision
if ! git diff --cached --quiet; then
  git commit -m "Deploy ${GITHUB_SHA:0:12}"
  git push origin HEAD:refs/heads/stand
fi
printf 'Release `%s` published to `stand`. Flux reconciles it from the cluster.\n' \
  "$GITHUB_SHA" >> "$GITHUB_STEP_SUMMARY"
