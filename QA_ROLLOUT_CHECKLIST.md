# QA, Security & Rollout Checklist

1. **Offline Draft Resilience:** Disable network -> count 3 items -> reload app -> verify `⚡ ያልተጠናቀቀ ቆጠራ` banner appears in `መጋዘን`.
2. **Hardware Back Button:** Open `ቆጠራ` -> press device Back button -> verify Focus Mode closes cleanly without exiting the app or losing scroll position.
3. **Double-Submit Idempotency:** Rapidly double-click `✓ ቆጠራ አጠናቅቅ` -> verify only 1 row is written in `tally_sessions`.
4. **Role & Cost-Price Isolation:** Verify `sales` role cannot see `ቆጠራ` button and `v_market_listings` never returns `cost_price`.
5. **Market Fault Isolation:** Simulate Market API error -> verify `መጋዘን` and `ቆጠራ` continue working with zero latency impact.
6. **Feature Flag Kill-Switch:** Set `ENABLE_MARKET_TAB: false` in `src/config/tabs.config.js` -> verify 4 remaining tabs render cleanly.
