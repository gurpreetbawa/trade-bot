## Adaptive Trend EA (MetaTrader 5)

An Expert Advisor for MetaTrader 5 that automates buy and sell decisions, manages entry/exit logic, and enforces risk controls. The bot watches a higher‑timeframe chart, waits for moving-average crossovers that align with trend momentum, sizes each position by risk, and manages every trade with ATR-based stops, optional break-even moves, and an ATR trailing stop.

### Strategy Highlights
- Uses fast/slow EMA crossovers on a configurable timeframe to trigger long/short entries.
- Calculates stop loss using ATR so volatility automatically scales risk distance.
- Take-profit targets are derived from a configurable reward-to-risk multiplier.
- Optional trailing stop (ATR-based) and break-even logic keep winners protected.
- Spread filter, trade-direction toggles, and automatic closing of opposite trades help maintain clean exposure.

### Key Inputs
- `InpSignalTF`: timeframe to evaluate the signal (default H1).
- `InpFastMAPeriod` / `InpSlowMAPeriod`: EMA lengths.
- `InpAtrStopMultiplier` and `InpTakeProfitRR`: control initial SL/TP distance.
- `InpFixedLots` or `InpRiskPercent`: choose fixed sizing or risk-based sizing per trade.
- `InpUseTrailing`, `InpTrailingATR`, `InpBreakEvenRR`: post-entry management settings.

See inline comments in `src/AdaptiveTrendEA.mq5` for the complete list of inputs.

### Installing & Testing
1. **Copy the EA**
   - Place `src/AdaptiveTrendEA.mq5` inside your MT5 data folder under `MQL5/Experts/AdaptiveTrendEA/`.
   - Open MetaEditor, refresh the `Experts` tree, and compile the file.
2. **Attach to Chart**
   - In MetaTrader 5, enable Algo Trading.
   - Drag the EA onto the chart of the symbol you want to trade. The EA can analyze a different timeframe via `InpSignalTF`, so you can keep the chart on any timeframe you prefer for monitoring.
3. **Configure Inputs**
   - Set either `InpFixedLots` (>0) or leave it at 0 to enable risk-based sizing via `InpRiskPercent`.
   - Adjust ATR multipliers, trailing stop settings, and allowed trade directions to suit your strategy and instrument.
4. **Forward Test First**
   - Use the MT5 Strategy Tester in visual mode to ensure the EA behaves as expected with your broker’s symbol settings before running it on a live account.

### Safety Notes
- Broker symbols can have custom contract sizes, tick values, or stop-distance restrictions. Confirm those details on your platform and adjust the EA inputs accordingly.
- Real-market execution can slip, requote, or partially fill; always validate on a demo environment before enabling live trading.

### Repository Layout
- `src/AdaptiveTrendEA.mq5` – the complete Expert Advisor source code.
- `readmd.md` – this guide.

Feel free to extend the EA by swapping the signal logic, plugging in additional filters, or integrating advanced money-management rules.
