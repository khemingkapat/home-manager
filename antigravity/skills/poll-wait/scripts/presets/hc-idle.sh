# desc: Herdr (hc) terminal waiting for sibling agent to become idle/done/exited (30s -> 15s)
# target: <TERMINAL_ID>

CMD="hc get '${PRESET_TARGET}'"
UNTIL_REGEX="${UNTIL_REGEX:-\\b(idle|done|exited)\\b}"
SLOW_REGEX="${SLOW_REGEX:-\\bworking\\b}"
[[ "$SLOW_INTERVAL_SET" -eq 0 ]] && SLOW_INTERVAL=30
[[ "$FAST_INTERVAL_SET" -eq 0 ]] && FAST_INTERVAL=15
