# desc: All GitHub Actions workflows for a commit/ref (auto-resolves short SHA or HEAD -> 40-char SHA; 30s -> 20s)
# target: <HEAD|branch|short-or-full-SHA>

# Gotcha: `gh run list --commit <short-sha>` silently returns `[]`! Always resolve to full 40-char SHA.
FULL_SHA="$(git rev-parse "${PRESET_TARGET}" 2>/dev/null || printf '%s' "${PRESET_TARGET}")"
if [[ ! "$FULL_SHA" =~ ^[0-9a-fA-F]{40}$ ]]; then
  echo "Error: --preset gh-commit requires a resolvable git ref or full 40-char SHA (got '${PRESET_TARGET}')." >&2
  exit 1
fi
PRESET_TARGET="${FULL_SHA}"
CMD="gh run list --commit '${FULL_SHA}' --json workflowName,status,conclusion --jq 'if length == 0 then \"QUEUED: no runs yet for ${FULL_SHA:0:7}\n__GH_COMMIT_PENDING__\" elif any(.[]; .status != \"completed\") then \"RUNNING: \" + (map(.workflowName + \"=\" + .status) | join(\", \")) + \"\n__GH_COMMIT_PENDING__\" elif all(.[]; .conclusion == \"success\" or .conclusion == \"skipped\" or .conclusion == \"neutral\") then \"PASSED: \" + (map(.workflowName + \"=\" + .conclusion) | join(\", \")) + \"\n__GH_COMMIT_PASS__\" else \"FAILED: \" + (map(.workflowName + \"=\" + (.conclusion // .status)) | join(\", \")) + \"\n__GH_COMMIT_FAIL__\" end'"
UNTIL_REGEX="${UNTIL_REGEX:-__GH_COMMIT_PASS__}"
FAIL_REGEX="${FAIL_REGEX:-__GH_COMMIT_FAIL__}"
SLOW_REGEX="${SLOW_REGEX:-__GH_COMMIT_PENDING__}"
[[ "$SLOW_INTERVAL_SET" -eq 0 ]] && SLOW_INTERVAL=30
[[ "$FAST_INTERVAL_SET" -eq 0 ]] && FAST_INTERVAL=20
