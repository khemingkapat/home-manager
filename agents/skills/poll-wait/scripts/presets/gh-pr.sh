# desc: GitHub PR CI checks (polls gh pr checks until all green or any fail; 45s -> 30s)
# target: <PR_NUMBER>

# Gotcha: gh pr checks exits 0 (all pass), 8 (pending), or non-zero (fail/error).
CMD="out=\$(gh pr checks '${PRESET_TARGET}' 2>&1); rc=\$?; echo \"\$out\"; if [[ \$rc -eq 0 ]]; then echo '__GH_PR_PASS__'; elif [[ \$rc -eq 8 ]]; then echo '__GH_PR_PENDING__'; else echo '__GH_PR_FAIL__'; fi"
UNTIL_REGEX="${UNTIL_REGEX:-__GH_PR_PASS__}"
FAIL_REGEX="${FAIL_REGEX:-__GH_PR_FAIL__}"
SLOW_REGEX="${SLOW_REGEX:-__GH_PR_PENDING__}"
[[ "$SLOW_INTERVAL_SET" -eq 0 ]] && SLOW_INTERVAL=45
[[ "$FAST_INTERVAL_SET" -eq 0 ]] && FAST_INTERVAL=30
