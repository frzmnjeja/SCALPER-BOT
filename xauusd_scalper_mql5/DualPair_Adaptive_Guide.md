# ⚡ Dual-Pair Adaptive Pro v3.00 (`XAUUSD` + `USDJPY`)

An adaptive MQL5 algorithmic trading engine calibrated across 10 years of macro volatility evolution (`2016–2026`), 2.5 years of hourly history (`2024–2026`), and recent intraday `M5`/`M15` market regimes, paired with an interactive Telegram Market Narrator & Position Sizing Assistant.

---

## 1. Key Quantitative Findings (2016–2026 Research)

1. **Structural Volatility Expansion:**
   - **XAUUSD (`GC=F` D1):** Daily ATR expanded ~11x over 10 years (`$10.60–$11.10` in 2017–2018 -> `$34.97` in 2024 -> `$63.75` in 2025 -> `$125.63` in 2026). Fixed point stops fail across regime shifts; all stops, targets, and shock shields must dynamically scale by `ATR(14)`.
   - **USDJPY (`USDJPY=X` D1):** Shifted from low-volatility `0.62–0.81 JPY` range (`2018–2020`, `ADX ~21`) to `1.47–1.56 JPY` trend/intervention cycles (`2022–2025`, `ADX ~28–32`).
2. **Walk-Forward Out-of-Sample Results (`M5` + `H1` HTF Alignment):**
   - **XAUUSD (`M5` + `H1` Pullback & Volatility Breakout, Spread `$0.25`):**
     - `M5 Half-1`: `51.2%` win rate, `PF = 1.33`, `+6.72 R`
     - `M5 Half-2`: `61.0%` win rate, `PF = 1.67`, `+11.08 R`
     - `H1 OOS (2025H2–2026)`: `60.9%` win rate, `PF = 1.72`, `+18.23 R` (`AUC = 0.726`)
   - **USDJPY (`M5` + `H1` Deep Pullback & Volatility Breakout, Spread `0.015 JPY`):**
     - `M5 Half-1`: `61.5%` win rate, `PF = 1.40`, `+2.25 R`
     - `M5 Half-2`: `66.7%` win rate, `PF = 2.06`, `+5.78 R`
   - Counter-trend range fading lost money on Gold and `USDJPY` outside tight Tokyo-only filters, so v3.00 prioritizes **Trend Pullback + Squeeze Breakout** with `SL >= 4.2x–4.5x Spread` efficiency gating and disables `USDJPY` Tokyo mean-reversion by default (`InpEnableTokyoRangeJPY = false`).
3. **Expectancy Reality:** No legitimate system can guarantee an 85%+ win rate in live FX/Gold without negative Risk:Reward or extreme overfitting. v3.00 targets **positive expectancy** (~55–65% win rate at `1:1.56–1:1.69+` R:R, plus split runner legs up to `~1:2.2` R:R).

---

## 2. How Balance-Aware Target Sizing & Splitting Works

- **Account Auto-Detection:** Detects `DEMO` vs `REAL` and `USD` vs `USC` (Cent) automatically on initialization.
- **Safety-First Target Calculation:**
  1. Converts `InpTargetProfitUSD` into account currency (`x1` for `USD`, `x100` for `USC`).
  2. Calculates `lotsForTarget = target / (tpDistance * pointValuePerLot)`.
  3. Caps lots against `InpMaxRiskPctPerSetup` (`2.0%` default) of live Equity, Free Margin (`<= 65%`), and `InpMaxLotCap` (`0.30` lots safety ceiling).
  4. Splits high-confidence setups into **1, 2, or 3 scaled orders** (Quick Core `0.75x TP`, Base `1.0x TP`, Runner `1.35x TP` trailed behind price via ATR).

---

## 3. Switching Easily Between Demo (`477682191`) & Real Cent (`161753404`)

1. Attach **`XAUUSD_USDJPY_Adaptive_Pro`** on ONE chart (`XAUUSDm` or `XAUUSDc`, M5). It trades **both** `XAUUSD` and `USDJPY` simultaneously.
2. To switch Demo ↔ Real in MT5:
   - Double-click your target account in **Navigator → Accounts**.
   - Click **Algo Trading** on the top toolbar to re-enable it (MT5 always disables Algo Trading on account switch).
   - Load [`DualPair_Real_Cent.set`](file:///C:/Users/HP/Desktop/PROJECTS/xauusd_scalper_mql5/DualPair_Real_Cent.set) when running Real Cent, or [`DualPair_Demo_USD.set`](file:///C:/Users/HP/Desktop/PROJECTS/xauusd_scalper_mql5/DualPair_Demo_USD.set) on Demo USD.

---

## 4. Telegram Commands (`@GoldTraderrProo_bot`)

| Command | Purpose |
|---|---|
| `/outlook` | Explains current H1 trend, M5 regime, why waiting, exact trigger price/conditions, and planned lot/R:R split |
| `/calc [pair] [usd]` | Live balance-aware calculator (e.g. `/calc xauusd 10`, `/calc usdjpy 5`, or `/calc`) |
| `/status` | Live account mode, Equity, US & JP News Shield, ADX, Spread, and wait reason for both pairs |
| `/trades` | Open trades across `XAUUSD` & `USDJPY` with live SL/TP and net P&L |
| `/account` | Balance, Equity, Free Margin, Daily P&L, and today's W/L count |
| `/mode [cons\|bal\|agg]` | Switch live risk cap between `1.0%`, `2.0%`, and `3.0%` |
| `/stop` / `/resume` | Pause entries or resume (refreshes equity baseline) |

---

## 5. Running 24/5 Online Without Your PC

Exness MT5 sub-accounts (`MT5Real21` / `MT5Trial9`) execute exclusively through MetaTrader 5:
1. **Free Right Now (Laptop):** Lid-close sleep is disabled on AC/battery, so MT5 + Telegram keep running 24/5 whenever your laptop is powered on and connected, controllable anywhere from your phone.
2. **Free Without PC — Exness Free VPS:**
   - Log in to your **Exness Personal Area** → **Exness benefits** → **Virtual Private Server** to check your live balance/equity eligibility (typically around `$500+` total balance/criteria).
   - Once approved, install MT5 on the Exness Windows VPS, copy [`XAUUSD_USDJPY_Adaptive_Pro.ex5`](file:///C:/Users/HP/Desktop/PROJECTS/xauusd_scalper_mql5/XAUUSD_USDJPY_Adaptive_Pro.ex5) into `MQL5/Experts/`, enable `WebRequest` for `https://api.telegram.org`, and close Remote Desktop — it will run 24/7 even with your PC completely off.
3. **Alternative Free Cloud VM:** A free-tier cloud VM (e.g., AWS Free Tier Windows/Linux+Wine or Oracle Cloud Always Free VM, requiring a card to verify identity) can also host MT5 24/7 at $0/month.
