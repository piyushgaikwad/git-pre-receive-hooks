#!/usr/bin/env bash
set -euo pipefail

# -------------------------------
# CONFIG
# -------------------------------

# Block *any* update (create/update/delete) to these protected branch namespaces
PROTECTED_PREFIXES=(
  "refs/heads/master/"
  "refs/heads/hotspot/"
  "refs/heads/release/"
)

# Allow pushes to protected branches only for these users (optional).
# NOTE: In plain Git over SSH, you may not reliably know the username unless your server exports it.
# Common variables: GL_ID (GitLab), GITHUB_USER (GHES custom), USER, SSH_ORIGINAL_COMMAND parsing, etc.
ALLOWLIST_USERS=(
  # "release-bot"
  # "ci-bot"
)

# Allowed branch namespace for *new branch creation*
# Recommended format: users/<user-id>/<team>/<anything...>
# This regex matches:
#   refs/heads/users/alice/platform/anything-here
ALLOWED_NEW_BRANCH_REGEX='^refs/heads/users/[a-zA-Z0-9._-]+/[a-zA-Z0-9._-]+/.+'

# Optional: If you want to allow some shared namespaces too (uncomment and add patterns):
# ALLOWED_NEW_BRANCH_REGEX='^(refs/heads/users/[a-zA-Z0-9._-]+/[a-zA-Z0-9._-]+/.+|refs/heads/teams/[a-zA-Z0-9._-]+/.+)'

# Git "all zeros" value indicates create/delete
ZERO_SHA="0000000000000000000000000000000000000000"

# -------------------------------
# HELPERS
# -------------------------------

get_actor() {
  # Best-effort; depends on your Git server.
  # GitLab: GL_ID may exist. Some servers set $USER. GHES typically doesn't expose actor to hooks.
  echo "${GL_ID:-${GITHUB_USER:-${USER:-unknown}}}"
}

is_allowlisted_user() {
  local actor="$1"
  for u in "${ALLOWLIST_USERS[@]}"; do
    [[ "$actor" == "$u" ]] && return 0
  done
  return 1
}

is_under_protected_prefix() {
  local refname="$1"
  for p in "${PROTECTED_PREFIXES[@]}"; do
    [[ "$refname" == "$p"* ]] && return 0
  done
  return 1
}

reject() {
  # print to stderr so it shows clearly in git output
  echo " ********************************"
  echo " PUSH REJECTED: $1" >&2
  echo " ********************************"
}

hint() {
  echo " ********************************"
  echo "   $1" >&2
  echo " ********************************"
}

# -------------------------------
# MAIN
# -------------------------------

actor="$(get_actor)"

errors=0

while read -r oldrev newrev refname; do
  # We only care about branches under refs/heads/
  [[ "$refname" == refs/heads/* ]] || continue

  # 1) Block any update to protected namespaces (master/*, hotspot/*, release/*)
  if is_under_protected_prefix "$refname"; then
    if is_allowlisted_user "$actor"; then
      # Allowlisted actor can proceed
      continue
    fi

    reject "Direct pushes are not allowed to protected branches: '$refname'"
    echo " ********************************"
    hint "Open a Pull Request / Merge Request instead."
    hint "Protected namespaces blocked: master/*, hotspot/*, release/*"
    echo " ********************************"
    errors=$((errors + 1))
    continue
  fi

  # Identify operation type
  is_create=false
  is_delete=false
  if [[ "$oldrev" == "$ZERO_SHA" && "$newrev" != "$ZERO_SHA" ]]; then
    is_create=true
  elif [[ "$newrev" == "$ZERO_SHA" && "$oldrev" != "$ZERO_SHA" ]]; then
    is_delete=true
  fi

  # 2) Enforce branch naming on NEW BRANCH CREATION
  if [[ "$is_create" == true ]]; then
    if ! [[ "$refname" =~ $ALLOWED_NEW_BRANCH_REGEX ]]; then
      reject "Branch name not allowed: '$refname'"
      echo " ********************************"
      hint "Create branches only under: users/<user-id>/<team>/<topic>"
      hint "Example: users/piyush/platform/JIRA-1234-rulesets-migration"
      hint "Allowed pattern (regex): $ALLOWED_NEW_BRANCH_REGEX"
      echo " ********************************"
      errors=$((errors + 1))
      continue
    fi
  fi

  # Optional: You can also restrict deletes, force pushes, etc. here if needed.
  # Example: block deletes outside users/ namespace:
  # if [[ "$is_delete" == true && ! "$refname" =~ ^refs/heads/users/ ]]; then
  #   reject "Deleting branches outside 'users/*' is not allowed: '$refname'"
  #   errors=$((errors + 1))
  # fi

done

if [[ "$errors" -gt 0 ]]; then
  echo " ********************************"
  echo "" >&2
  echo "Summary: $errors rule violation(s)." >&2
  echo " ********************************"
  exit 1
fi

exit 0
