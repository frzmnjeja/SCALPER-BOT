"""Final clean backtest verification & calibration export for Dual-Pair M5 Adaptive EA."""

from __future__ import annotations

import json
from pathlib import Path
import numpy as np
import pandas as pd

from optimize_regime_rules import load_tf, merge_htf
from train_adaptive_models import metrics, resample_ohlcv

RESEARCH_DIR = Path(__file__).parent


def backtest_unified_m5(
    d: pd.DataFrame,
    spread: float,
    sl_m: float = 1.7,
    tp_m: float = 2.8,
    be_r: float = 1.15,
    min_sp_mult: float = 4.2,
    use_sess: bool = True,
) -> dict[str, float]:
    opens = d["Open"].to_numpy()
    highs = d["High"].to_numpy()
    lows = d["Low"].to_numpy()
    closes = d["Close"].to_numpy()
    ema9 = d["ema9"].to_numpy()
    ema21 = d["ema21"].to_numpy()
    ema50 = d["ema50"].to_numpy()
    rsi = d["rsi14"].to_numpy()
    atr = d["atr14"].to_numpy()
    atr_ratio = d["atr_ratio"].to_numpy()
    adx = d["adx14"].to_numpy()
    pdi = d["plus_di"].to_numpy()
    mdi = d["minus_di"].to_numpy()
    er = d["er20"].to_numpy()
    dhi = d["donch_hi20"].to_numpy()
    dlo = d["donch_lo20"].to_numpy()

    h1_c = d["h1_Close"].to_numpy()
    h1_e50 = d["h1_ema50"].to_numpy()
    h1_e200 = d["h1_ema200"].to_numpy()
    h1_er = d["h1_er20"].to_numpy()
    h1_pdi = d["h1_plus_di"].to_numpy()
    h1_mdi = d["h1_minus_di"].to_numpy()
    hours = d.index.hour.to_numpy()

    in_pos = 0
    entry = sl = tp = init_risk = 0.0
    be_moved = False
    bars_held = 0
    res = []

    for i in range(5, len(d) - 1):
        if in_pos != 0:
            bars_held += 1
            if in_pos == 1:
                if lows[i] <= sl:
                    res.append((sl - entry - spread) / init_risk); in_pos = 0; continue
                if highs[i] >= tp:
                    res.append((tp - entry - spread) / init_risk); in_pos = 0; continue
                if be_r > 0 and not be_moved and (highs[i] - entry) >= be_r * init_risk:
                    sl = max(sl, entry + spread * 1.1); be_moved = True
                if bars_held >= 48:
                    res.append((closes[i] - entry - spread) / init_risk); in_pos = 0; continue
            else:
                if highs[i] >= sl:
                    res.append((entry - sl - spread) / init_risk); in_pos = 0; continue
                if lows[i] <= tp:
                    res.append((entry - tp - spread) / init_risk); in_pos = 0; continue
                if be_r > 0 and not be_moved and (entry - lows[i]) >= be_r * init_risk:
                    sl = min(sl, entry - spread * 1.1); be_moved = True
                if bars_held >= 48:
                    res.append((entry - closes[i] - spread) / init_risk); in_pos = 0; continue

        if in_pos != 0:
            continue
        hr = int(hours[i])
        if use_sess and not (6 <= hr <= 19):
            continue
        cur_atr = atr[i - 1]
        if cur_atr <= 0 or (cur_atr * sl_m) < (spread * min_sp_mult):
            continue
        if (highs[i - 1] - lows[i - 1]) > cur_atr * 2.4:
            continue

        h1_bull = h1_c[i - 1] > h1_e50[i - 1] and h1_e50[i - 1] > h1_e200[i - 1] and h1_pdi[i - 1] > h1_mdi[i - 1]
        h1_bear = h1_c[i - 1] < h1_e50[i - 1] and h1_e50[i - 1] < h1_e200[i - 1] and h1_mdi[i - 1] > h1_pdi[i - 1]

        sig = 0
        # 1. Trend EMA21-50 zone pullback + resumption close beyond EMA9
        if adx[i - 1] >= 19.0 and er[i - 1] >= 0.20 and h1_er[i - 1] >= 0.16:
            dip_b = min(lows[i - 1], lows[i - 2]) <= ema21[i - 1] and closes[i - 1] > ema50[i - 1]
            dip_s = max(highs[i - 1], highs[i - 2]) >= ema21[i - 1] and closes[i - 1] < ema50[i - 1]
            if h1_bull and dip_b and closes[i - 1] > ema9[i - 1] and closes[i - 1] > opens[i - 1] and pdi[i - 1] > mdi[i - 1] and rsi[i - 1] < 68.0:
                sig = 1
            elif h1_bear and dip_s and closes[i - 1] < ema9[i - 1] and closes[i - 1] < opens[i - 1] and mdi[i - 1] > pdi[i - 1] and rsi[i - 1] > 32.0:
                sig = -1

        # 2. Volatility squeeze Donchian breakout (London/NY 07-19 UTC)
        if sig == 0 and (not use_sess or (7 <= hr <= 19)) and atr_ratio[i - 1] >= 1.10 and adx[i - 1] >= 20.0:
            if closes[i - 1] > dhi[i - 1] and h1_bull and pdi[i - 1] > mdi[i - 1]:
                sig = 1
            elif closes[i - 1] < dlo[i - 1] and h1_bear and mdi[i - 1] > pdi[i - 1]:
                sig = -1

        if sig != 0:
            in_pos = sig
            entry = opens[i]
            init_risk = cur_atr * sl_m
            sl = entry - sig * init_risk
            tp = entry + sig * (cur_atr * tp_m)
            be_moved = False
            bars_held = 0

    arr = np.array(res)
    m = metrics(arr)
    if len(arr):
        eq = np.cumsum(arr)
        pk = np.maximum.accumulate(np.insert(eq, 0, 0.0))[1:]
        m["max_dd_r"] = round(float(np.max(pk - eq)), 2)
    else:
        m["max_dd_r"] = 0.0
    return m


def main() -> None:
    results = {}
    for sym, sp in [("XAUUSD", 0.25), ("USDJPY", 0.015)]:
        h1 = load_tf(sym, "H1")
        h4 = resample_ohlcv(h1, "4h")
        m5 = load_tf(sym, "M5")

        m5_m = merge_htf(m5, h1)
        h1_m = merge_htf(h1, h4)
        mid = m5_m.index[len(m5_m) // 2]

        r = {
            "M5_H1": backtest_unified_m5(m5_m[m5_m.index < mid], sp),
            "M5_H2": backtest_unified_m5(m5_m[m5_m.index >= mid], sp),
            "M5_ALL": backtest_unified_m5(m5_m, sp),
            "H1_IS": backtest_unified_m5(h1_m[h1_m.index < pd.Timestamp("2025-07-01", tz="UTC")], sp),
            "H1_OOS": backtest_unified_m5(h1_m[h1_m.index >= pd.Timestamp("2025-07-01", tz="UTC")], sp),
        }
        results[sym] = r
        print(f"\n=== UNIFIED ADAPTIVE RESULT: {sym} ===")
        for k, v in r.items():
            print(f"  {k:8s}: {v}")

    (RESEARCH_DIR / "unified_backtest.json").write_text(json.dumps(results, indent=2), encoding="utf-8")


if __name__ == "__main__":
    main()
