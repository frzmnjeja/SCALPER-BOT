# ⚜️ XAUUSD Scalper Pro v2.00 ⚜️
### Institutional M5 Algorithmic Scalping Engine for MetaTrader 5

---

> [!CAUTION]
> **RISK DISCLAIMER:** Trading foreign exchange and spot gold (XAUUSD) on margin carries a high level of risk and may not be suitable for all investors. High leverage can work against you as well as for you. Before deciding to trade gold with algorithmic systems, carefully consider your investment objectives, level of experience, and risk appetite. Past performance in backtests is never a guarantee of future live performance. **Always test thoroughly on an MT5 demo account for at least 4 to 8 weeks before considering live capital.**

---

## 📌 Architecture & Strategy Logic

`XAUUSD_Scalper_Pro` is built to capitalize on institutional gold order flow while insulating the trading account from the volatility and spread anomalies characteristic of spot gold.

```
┌────────────────────────────────────────────────────────────────────────┐
│                        TICK EXECUTION PIPELINE                         │
├────────────────────────────────────────────────────────────────────────┤
│ 1. Emergency Hard Equity Check (Instant close if session loss >= 8%)    │
│ 2. Daily Drawdown Circuit Breaker (Halt for day if loss >= 3%)         │
│ 3. Position Management Engine (Breakeven, ATR Trailing, Partial Scale) │
│ 4. Low-CPU HUD Telemetry Update (Throttled to 500ms intervals)         │
│ 5. New Bar Gate (Signal calculations run strictly on completed Bar 1)  │
│ 6. Multi-EMA Macro Trend Filter (200 EMA + 21 EMA + 9 EMA)             │
│ 7. ADX Regime Filter (Blocks entries during low-momentum chop < 22.0)  │
│ 8. Verified Pullback Logic (Requires prior RSI value-zone dip)         │
│ 9. High-Impact US News Shield (Throttled 60s MT5 Calendar API cache)   │
│ 10. Dynamic ATR Risk Sizing & Min Stop Level Broker Guard              │
└────────────────────────────────────────────────────────────────────────┘
```

---

## ⚙️ Complete Parameter Glossary

### 1. Strategy & Trend Regime
| Parameter | Default | Range / Format | Description |
| :--- | :--- | :--- | :--- |
| `InpFastEMAPeriod` | `9` | `5 – 15` | Fast exponential moving average for immediate pullback reaction. |
| `InpMediumEMAPeriod`| `21` | `14 – 34` | Dynamic support / resistance moving average. |
| `InpTrendEMAPeriod` | `200` | `100 – 300` | Macro trend filter. Buys only above, Sells only below. |
| `InpStrictAlignment`| `false`| `true / false` | If true, requires close price above all 3 EMAs simultaneously. |
| `InpUseADXFilter` | `true` | `true / false` | Blocks trades when market is in dead sideways chop. |
| `InpADXPeriod` | `14` | `7 – 21` | Average Directional Index period. |
| `InpMinADXLevel` | `22.0` | `20.0 – 30.0` | Minimum ADX value required to authorize an entry. |

### 2. Momentum & Pullback Validation
| Parameter | Default | Units | Description |
| :--- | :--- | :--- | :--- |
| `InpRSIPeriod` | `14` | Bars | Relative Strength Index calculation period. |
| `InpRSIUpperLevel` | `55.0` | Index ($0\text{--}100$) | Bullish confirmation level. RSI must cross back above this. |
| `InpRSILowerLevel` | `45.0` | Index ($0\text{--}100$) | Bearish confirmation level. RSI must cross back below this. |
| `InpRSIPullbackMin` | `48.0` | Index ($0\text{--}100$) | Max RSI level during preceding 3 bars to qualify a true Buy pullback. |
| `InpRSIPullbackMax` | `52.0` | Index ($0\text{--}100$) | Min RSI level during preceding 3 bars to qualify a true Sell pullback. |
| `InpATRPeriod` | `14` | Bars | Average True Range period for volatility measurement. |
| `InpATRMultiplierSL`| `1.5` | Multiplier | Stop loss distance $= \text{ATR} \times 1.5$ (Dynamic \$ / points). |
| `InpATRMultiplierTP`| `2.5` | Multiplier | Take profit distance $= \text{ATR} \times 2.5$ ($1:1.67$ Risk/Reward). |

### 3. Risk & Capital Preservation
| Parameter | Default | Units | Description |
| :--- | :--- | :--- | :--- |
| `InpLotMode` | `DYNAMIC` | Enum | `LOT_MODE_DYNAMIC` (% account equity) or `LOT_MODE_FIXED`. |
| `InpRiskPercent` | `1.0` | `%` | Percentage of account equity risked per trade. |
| `InpFixedLotSize` | `0.01` | Lots | Lot size used if `InpLotMode` is set to Fixed. |
| `InpMaxSpreadPoints`| `45.0` | Points ($10\text{ pts} = \$0.10$) | Maximum allowed spread. Rejects entries if spread is wider. |
| `InpDailyMaxLossPct`| `3.0` | `%` | Daily equity loss circuit breaker. Halts trading for the day. |
| `InpHardEquityStopPct`|`8.0` | `%` | Emergency hard equity liquidation stop. Closes all trades instantly. |
| `InpMaxOpenTrades` | `1` | Count | Maximum simultaneous positions allowed on Gold. |
| `InpMaxDailyTrades` | `8` | Count | Maximum total trades allowed per day (Prevents overtrading). |
| `InpMaxConscLosses` | `3` | Count | Consecutive losses allowed before trading is paused until next day. |

### 4. Position Management & Partial Scale-Out
| Parameter | Default | Units | Description |
| :--- | :--- | :--- | :--- |
| `InpUseBreakeven` | `true` | `true / false` | Automatically moves Stop Loss to entry once in profit. |
| `InpBreakevenTriggerR`| `1.0` | $R$ Multiple | Profit distance ($1.0 \times \text{Initial SL}$) required to trigger BE. |
| `InpBreakevenLockPts`| `10.0` | Points | Points locked above/below entry price ($10\text{ pts} = \$0.10$). |
| `InpUseTrailingStop` | `true` | `true / false` | Trailing stop behind market price. |
| `InpTrailingStartR` | `1.5` | $R$ Multiple | Profit required to activate trailing stop. |
| `InpTrailingStepPts`| `15.0` | Points | Trailing buffer distance behind current market price. |
| `InpUsePartialClose` | `true` | `true / false` | Closes $50\%$ of volume at $+1.5R$ and lets remainder run. |
| `InpMaxTradeBars` | `40` | Bars (M5) | Stale trade exit. Closes position if open $>40$ bars without hitting TP. |

### 5. News & Session Filters
| Parameter | Default | Units | Description |
| :--- | :--- | :--- | :--- |
| `InpUseTimeFilter` | `true` | `true / false` | Restricts trading to high-liquidity market hours. |
| `InpStartHourGMT` | `8` | GMT Hour | London session opening hour. |
| `InpEndHourGMT` | `18` | GMT Hour | NY session afternoon cutoff hour. |
| `InpAvoidRollover` | `true` | `true / false` | Freezes trading during daily swap/rollover (21:50–23:10 GMT). |
| `InpUseNewsFilter` | `true` | `true / false` | MT5 high-impact US economic news shield. |
| `InpNewsBeforeMinutes`| `30` | Minutes | Minutes before red-folder news to suspend order placement. |
| `InpNewsAfterMinutes` | `30` | Minutes | Minutes after red-folder news to resume order placement. |
| `InpUseShockFilter` | `true` | `true / false` | Volatility shock guard against unscheduled news flash crashes. |
| `InpShockMultiplier`| `2.5` | Multiplier | Triggers shock freeze if candle range $> 2.5 \times \text{ATR}$. |

---

## 📁 Pre-Configured Preset (.set) Files

We provide two pre-optimized parameter profiles in this folder:
1. **[`XAUUSD_M5_Conservative.set`](file:///C:/Users/HP/Desktop/PROJECTS/xauusd_scalper_mql5/XAUUSD_M5_Conservative.set):**
   * $0.5\%$ risk per trade, strict 3-EMA alignment, $\text{ADX} \ge 24.0$, max 4 trades/day, 45-minute pre/post news freeze. Recommended for prop firm evaluations and funded live accounts.
2. **[`XAUUSD_M5_Aggressive.set`](file:///C:/Users/HP/Desktop/PROJECTS/xauusd_scalper_mql5/XAUUSD_M5_Aggressive.set):**
   * $1.0\%$ risk per trade, flexible EMA alignment, $\text{ADX} \ge 20.0$, max 10 trades/day, aggressive trailing at $+1.3R$. Recommended for high-velocity trend capturing.

### How to Load a `.set` File in MT5:
1. Attach `XAUUSD_Scalper_Pro` to an **XAUUSD M5** chart.
2. In the EA Properties window, click the **Inputs** tab.
3. Click the **Load** button at the bottom right.
4. Select `XAUUSD_M5_Conservative.set` or `XAUUSD_M5_Aggressive.set` and click **Open**.

---

## 🔍 Broker Verification & Calibration Guide

Before live trading, verify your broker's XAUUSD contract specifications:
1. Open MT5 **Market Watch** (`Ctrl + M`).
2. Right-click **XAUUSD** (or `GOLD`) and select **Specification**.
3. Verify the following parameters:
   * **Contract Size:** Standard is $100$ oz. (If your broker uses $10$ or $1000$, the bot auto-calibrates via `SYMBOL_TRADE_TICK_VALUE`).
   * **Digits:** Usually $2$ digits (e.g. `2650.50`) or $3$ digits (e.g. `2650.505`). The bot uses `_Point` and `_Digits` to adapt automatically.
   * **Stops Level (`SYMBOL_TRADE_STOPS_LEVEL`):** The minimum distance from current price where stops can be placed. The bot checks this before placing orders to eliminate `INVALID_STOPS` errors.
   * **Filling Mode:** Check whether your broker requires `Fill or Kill (FOK)`, `Immediate or Cancel (IOC)`, or `Return`. The bot automatically detects and applies this setting.

---

## 🛠️ Troubleshooting & Error Reference

| Issue / Error | Root Cause | Solution |
| :--- | :--- | :--- |
| **No trades are opening** | ADX filter or News filter active | Check HUD. If `Market Regime: Chop` or `News Shield: PAUSED`, the bot is deliberately protecting your capital. |
| **Retcode 10015 (Invalid Price)** | High slippage or fast market | Increase `InpOrderDeviation` to `25` or `30` points. |
| **Retcode 10016 (Invalid Stops)** | Broker requires wider SL/TP | The bot auto-pads stops to `STOPS_LEVEL + 10 pts`. If this persists, increase `InpATRMultiplierSL` to `1.8`. |
| **Retcode 10030 (Unsupported Filling Mode)** | Broker strictly uses IOC or FOK | The bot auto-detects this in `OnInit()`. Ensure your broker allows Algo Trading on the account. |
| **HUD isn't visible** | Hidden under chart background | Press `F8` on the chart, go to the **Common** tab, and uncheck **Chart on foreground**. |
| **Audit log location** | Where are persistent trade logs? | Go to MT5 menu: `File -> Open Common Data Folder -> Files -> XAUUSD_Scalper_Audit.csv`. |
