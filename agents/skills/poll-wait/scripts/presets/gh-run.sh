# desc: Single GitHub Actions workflow run by ID (polls gh run view until completed; 30s -> 20s)
# target: <RUN_ID>

if [[ ! "$PRESET_TARGET" =~ ^[0-9]+$ ]]; then
  echo "Error: --preset gh-run requires a numeric GitHub Actions run ID (got '${PRESET_TARGET}')." >&2
  exit 1
fi
CMD="gh run view '${PRESET_TARGET}' --json workflowName,status,conclusion --jq 'if .status != \"completed\" then \"RUNNING: \" + .workflowName + \"=\" + .status + \"\n__GH_RUN_PENDING__\" elif (.conclusion == \"success\" or .conclusion == \"skipped\" or .conclusion == \"neutral\") then \"PASSED: \" + .workflowName + \"=\" + .conclusion + \"\n__GH_RUN_PASS__\" else \"FAILED: \" + .workflowName + \"=\" + (.conclusion // .status) + \"\n__GH_RUN_FAIL__\" end'"
UNTIL_REGEX="${UNTIL_REGEX:-__GH_RUN_PASS__}"
FAIL_REGEX="${FAIL_REGEX:-__GH_RUN_FAIL__}"
SLOW_REGEX="${SLOW_REGEX:-__GH_RUN_PENDING__}"
[[ "$SLOW_INTERVAL_SET" -eq 0 ]] && SLOW_INTERVAL=30
[[ "$FAST_INTERVAL_SET" -eq 0 ]] && FAST_INTERVAL=20
