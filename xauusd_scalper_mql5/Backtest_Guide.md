# 📈 Backtest & Strategy Tester Validation Guide
## Complete Protocol for Backtesting XAUUSD Scalper Pro in MT5

---

## 1. Strategy Tester Configuration

To obtain accurate, institutional-grade backtest results on Gold (XAUUSD), configure your MetaTrader 5 Strategy Tester (`Ctrl + R`) with the following exact settings:

| Setting | Required Value | Why It Matters |
| :--- | :--- | :--- |
| **Expert Advisor** | `XAUUSD_Scalper_Pro.ex5` | Compiled binary of the EA. |
| **Symbol** | `XAUUSD` (or `GOLD`) | The target asset. |
| **Timeframe** | `M5` | 5-Minute Chart. |
| **Date Range** | `Custom Period` (Last 12 to 24 Months) | Covers both trending and choppy regimes. |
| **Modeling** | **"Every tick based on real ticks"** | **MANDATORY FOR GOLD.** 1-minute OHLC misses intrabar spikes and spread blowouts. |
| **Deposit** | `$5,000` or `$10,000` | Match your planned live or prop firm starting balance. |
| **Leverage** | `1:30` to `1:100` | Realistic leverage allowed by regulated brokers. |
| **Spread** | `Current` or `30 points` | Simulates realistic live trading costs ($0.30 spread). |

---

## 2. Recommended Parameter Sets for Testing

### Profile A: Conservative Backtest
1. Load **`XAUUSD_M5_Conservative.set`** in the Inputs tab.
2. Focus on:
   * **Max Drawdown:** Target $< 6.0\%$
   * **Profit Factor:** Target $> 1.65$
   * **Sharpe Ratio:** Target $> 1.80$
   * **Expected Payoff:** Target $> \$15.00$ per trade

### Profile B: Aggressive Growth Backtest
1. Load **`XAUUSD_M5_Aggressive.set`** in the Inputs tab.
2. Focus on:
   * **Annualized Return:** Higher trade frequency ($6\text{--}10\text{ trades/day}$).
   * **Recovery Factor:** Target $> 3.0$
   * **Win Rate:** Target $48\%\text{--}55\%$ with an average win-to-loss ratio $> 1.8$.

---

## 3. Genetic Optimization Protocol (Fine-Tuning for Your Broker)

If you want to optimize the parameters specifically for your broker's execution speed and spread profile:

1. In the Strategy Tester, select **Optimization: "Fast genetic based algorithm"**.
2. Optimization criterion: **"Complex Criterion max"** or **"Sharpe Ratio max"**.
3. Under the **Inputs** tab, check the boxes for only the following 4 parameters:
   * `InpFastEMAPeriod`: Start: `7`, Step: `1`, Stop: `11`
   * `InpMediumEMAPeriod`: Start: `18`, Step: `2`, Stop: `26`
   * `InpMinADXLevel`: Start: `20.0`, Step: `1.0`, Stop: `26.0`
   * `InpATRMultiplierSL`: Start: `1.3`, Step: `0.1`, Stop: `1.8`
4. Click **Start**.
5. Once completed, review the **Optimization Graph (2D/3D)**. Choose parameter clusters that show flat, consistent plateaus of profitability rather than isolated, overfitted spikes.

---

## 4. Forward Walk / Out-of-Sample Validation

Never trade an overfitted model. Always perform a 2-step validation:
1. **In-Sample Period (80% of data):** Optimize parameters across the first 16 months.
2. **Out-of-Sample Period (20% of data):** Run the best parameter set on the remaining 4 months of unseen historical data.
3. If the performance, win rate, and drawdown remain consistent on the unseen data, the strategy is mathematically robust and ready for demo testing.
