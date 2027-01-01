# desc: GitHub PR merge watch (polls gh pr view until MERGED or CLOSED; 180s -> 60s)
# target: <PR_NUMBER_OR_URL>

# Gotcha: transient network/sleep errors from gh pr view must stay pending, not emit __GH_PR_CLOSED__.
CMD="out=\$(gh pr view '${PRESET_TARGET}' --json state,isDraft,url --jq '[.state, (.isDraft|tostring), .url] | join(\" \")' 2>&1); rc=\$?; echo \"\$out\"; if [[ \$rc -ne 0 ]]; then echo '__GH_PR_RETRY__'; else read -r st draft _ <<<\"\$out\"; if [[ \"\$st\" == 'MERGED' ]]; then echo '__GH_PR_MERGED__'; elif [[ \"\$st\" == 'CLOSED' ]]; then echo '__GH_PR_CLOSED__'; elif [[ \"\$draft\" == 'true' ]]; then echo '__GH_PR_DRAFT__'; else echo '__GH_PR_READY__'; fi; fi"
UNTIL_REGEX="${UNTIL_REGEX:-__GH_PR_MERGED__}"
FAIL_REGEX="${FAIL_REGEX:-__GH_PR_CLOSED__}"
SLOW_REGEX="${SLOW_REGEX:-__GH_PR_DRAFT__|__GH_PR_RETRY__}"
[[ "$SLOW_INTERVAL_SET" -eq 0 ]] && SLOW_INTERVAL=180
[[ "$FAST_INTERVAL_SET" -eq 0 ]] && FAST_INTERVAL=60
