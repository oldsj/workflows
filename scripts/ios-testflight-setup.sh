#!/usr/bin/env bash
# Sets up the GitHub environment that ios-testflight.yml runs in. Safe to re-run: it overwrites
# the secrets and variables it manages and never prints a secret.
#
#   ios-testflight-setup.sh <owner/repo> <bundle-id> [--var KEY=VALUE]... [--environment NAME]
#                           [--key-file AuthKey_XXXXXXXXXX.p8]
#
# --var KEY=VALUE  adds a build setting to the IOS_XCCONFIG variable (repeat it; values may use
#                  letters, digits and . _ : / @ + - only).
# The App Store Connect API key comes from --key-file, or the one AuthKey_*.p8 in ~/ios-keys.
# The issuer ID comes from $ASC_ISSUER_ID or a prompt; the Team ID from $APPLE_TEAM_ID or a prompt.
# Needs: gh logged in with admin rights on the repository.
set -euo pipefail

usage() { sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
die() { echo "error: $1" >&2; exit 1; }

[[ $# -ge 2 ]] || usage
REPO=$1 BUNDLE=$2; shift 2
ENVN=testflight KEYFILE=
XC=()
while (($#)); do
  case $1 in
    --var) [[ $# -ge 2 ]] || usage
      [[ $2 =~ ^[A-Z][A-Z0-9_]*=[A-Za-z0-9._:/@+-]*$ ]] || die "--var wants KEY=VALUE (KEY in capitals; value of letters, digits and . _ : / @ + -)."
      XC+=("${2%%=*} = ${2#*=}"); shift 2 ;;
    --environment) [[ $# -ge 2 ]] || usage; ENVN=$2; shift 2 ;;
    --key-file) [[ $# -ge 2 ]] || usage; KEYFILE=$2; shift 2 ;;
    *) usage ;;
  esac
done
[[ $REPO =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || die "repository must look like owner/name."
[[ $BUNDLE =~ ^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$ ]] || die "bundle ID has characters Apple does not allow."
[[ $ENVN =~ ^[A-Za-z0-9._-]+$ ]] || die "environment name has odd characters."

if [[ -z $KEYFILE ]]; then
  shopt -s nullglob
  keys=("$HOME"/ios-keys/AuthKey_*.p8)
  [[ ${#keys[@]} -eq 1 ]] || die "expected exactly one AuthKey_*.p8 in ~/ios-keys (found ${#keys[@]}); use --key-file."
  KEYFILE=${keys[0]}
fi
[[ -r $KEYFILE ]] || die "cannot read $KEYFILE."
KEY_ID=$(basename "$KEYFILE" .p8); KEY_ID=${KEY_ID#AuthKey_}
[[ $KEY_ID =~ ^[A-Z0-9]{10}$ ]] || die "the key file must be named AuthKey_<10-character key ID>.p8."
echo "Using key $KEY_ID for $REPO (environment $ENVN)."

ISSUER=${ASC_ISSUER_ID:-}
[[ -n $ISSUER ]] || read -r -p "Issuer ID (the UUID at the top of the App Store Connect keys page): " ISSUER
[[ $ISSUER =~ ^[0-9a-fA-F-]{36}$ ]] || die "that does not look like an Issuer ID."
TEAM=${APPLE_TEAM_ID:-}
[[ -n $TEAM ]] || read -r -p "Team ID (10 characters, Apple Developer > Membership details): " TEAM
[[ $TEAM =~ ^[A-Z0-9]{10}$ ]] || die "that does not look like a Team ID."

echo "Environment and approval..."
uid=$(gh api user --jq .id)
branch=$(gh repo view "$REPO" --json defaultBranchRef --jq .defaultBranchRef.name)
gh api -X PUT "repos/$REPO/environments/$ENVN" --input - >/dev/null <<JSON
{"reviewers":[{"type":"User","id":$uid}],"deployment_branch_policy":{"protected_branches":false,"custom_branch_policies":true}}
JSON
# A policy that already exists answers 422; that is fine on a re-run.
gh api -X POST "repos/$REPO/environments/$ENVN/deployment-branch-policies" -f name="$branch" -f type=branch >/dev/null 2>&1 || true
gh api -X POST "repos/$REPO/environments/$ENVN/deployment-branch-policies" -f name='ios-v*' -f type=tag >/dev/null 2>&1 || true

echo "Secrets..."
gh secret set ASC_KEY_P8 --env "$ENVN" --repo "$REPO" <"$KEYFILE"
printf %s "$KEY_ID" | gh secret set ASC_KEY_ID --env "$ENVN" --repo "$REPO"
printf %s "$ISSUER" | gh secret set ASC_ISSUER_ID --env "$ENVN" --repo "$REPO"
printf %s "$TEAM" | gh secret set APPLE_TEAM_ID --env "$ENVN" --repo "$REPO"

echo "Variables..."
gh variable set IOS_BUNDLE_ID --env "$ENVN" --repo "$REPO" --body "$BUNDLE"
if ((${#XC[@]})); then
  printf '%s\n' "${XC[@]}" | gh variable set IOS_XCCONFIG --env "$ENVN" --repo "$REPO"
else
  gh variable delete IOS_XCCONFIG --env "$ENVN" --repo "$REPO" >/dev/null 2>&1 || true
fi

echo
gh secret list --env "$ENVN" --repo "$REPO"
gh variable list --env "$ENVN" --repo "$REPO"
echo "Done. Next: Actions > the release workflow > Run workflow, then approve the run."
