#!/bin/bash
# One-time setup, runnable on the cloud Linux development host as well as a Mac.
set -euo pipefail
cd "$(dirname "$0")/.."
repository="${1:-yuruotong1/autoMate}"
folder="${XDG_CONFIG_HOME:-$HOME/.config}/automate"
key="$folder/sparkle-ed25519.key"
secrets=$(gh secret list --repo "$repository" --json name --jq '.[].name')
variables=$(gh variable list --repo "$repository" --json name --jq '.[].name')
while IFS= read -r name; do
 case "$name" in
  SPARKLE_PRIVATE_KEY|SPARKLE_PUBLIC_KEY)
   echo 'Update keys already configured. Refusing to replace an existing release identity.' >&2
   exit 1 ;;
 esac
done <<< "$secrets
$variables"
umask 077
mkdir -p "$folder"
if [[ ! -e "$key" ]]; then
 node mac/update-key.mjs generate "$key" >/dev/null
fi
public=$(node mac/update-key.mjs public "$key")
gh secret set SPARKLE_PRIVATE_KEY --repo "$repository" < "$key"
printf '%s' "$public" | gh variable set SPARKLE_PUBLIC_KEY --repo "$repository"
printf 'Update keys configured. Keep the private backup at %s. Never commit it.\n' "$key"
