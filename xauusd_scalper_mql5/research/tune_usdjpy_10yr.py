"""Fast regime & rule verification specifically for USDJPY across 10y D1, 2.5y H1, and M5/M15."""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np
import pandas as pd
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import roc_auc_score
from sklearn.preprocessing import StandardScaler

from optimize_regime_rules import load_tf, merge_htf
from train_adaptive_models import metrics, resample_ohlcv

RESEARCH_DIR = Path(__file__).parent


def eval_usdjpy_variants(d: pd.DataFrame, spread: float, label: str, use_sess: bool = True) -> None:
    opens = d["Open"].to_numpy()
    highs = d["High"].to_numpy()
    lows = d["Low"].to_numpy()
    closes = d["Close"].to_numpy()
    ema9 = d["ema9"].to_numpy()
    ema21 = d["ema21"].to_numpy()
    ema50 = d["ema50"].to_numpy()
    ema200 = d["ema200"].to_numpy()
    rsi = d["rsi14"].to_numpy()
    atr = d["atr14"].to_numpy()
    atr_ratio = d["atr_ratio"].to_numpy()
    adx = d["adx14"].to_numpy()
    pdi = d["plus_di"].to_numpy()
    mdi = d["minus_di"].to_numpy()
    er = d["er20"].to_numpy()
    z = d["zscore20"].to_numpy()
    dhi = d["donch_hi20"].to_numpy()
    dlo = d["donch_lo20"].to_numpy()
    h1_c = d["h1_Close"].to_numpy()
    h1_e50 = d["h1_ema50"].to_numpy()
    h1_e200 = d["h1_ema200"].to_numpy()
    h1_adx = d["h1_adx14"].to_numpy()
    h1_er = d["h1_er20"].to_numpy()
    h1_pdi = d["h1_plus_di"].to_numpy()
    h1_mdi = d["h1_minus_di"].to_numpy()
    hours = d.index.hour.to_numpy()
    n = len(d)

    print(f"\n--- USDJPY {label} (n={n:,}) ---")
    for cfg, sl_m, tp_m, be_r, min_sp in [
        ("A: Trend50+Brk NoBE 1.8:2.8", 1.8, 2.8, 0.0, 4.5),
        ("B: Trend50+Brk BE1.2 1.8:2.8", 1.8, 2.8, 1.2, 4.5),
        ("C: Range(All) NoBE 1.5:2.2", 1.5, 2.2, 0.0, 4.5),
        ("D: Range+Brk BE1.0 1.6:2.5", 1.6, 2.5, 1.0, 4.5),
        ("E: Trend+Brk+Range NoBE 1.7:2.6", 1.7, 2.6, 0.0, 4.5),
    ]:
        in_pos = 0
        entry = sl = tp = init_risk = 0.0
        be_moved = False
        bars_held = 0
        res = []
        for i in range(5, n - 1):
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
            if use_sess and hr in (21, 22, 23):
                continue
            cur_atr = atr[i - 1]
            if cur_atr <= 0 or (cur_atr * sl_m) < (spread * min_sp):
                continue
            if (highs[i - 1] - lows[i - 1]) > cur_atr * 2.4:
                continue

            h1_bull = h1_c[i - 1] > h1_e50[i - 1] and h1_e50[i - 1] > h1_e200[i - 1] and h1_pdi[i - 1] > h1_mdi[i - 1]
            h1_bear = h1_c[i - 1] < h1_e50[i - 1] and h1_e50[i - 1] < h1_e200[i - 1] and h1_mdi[i - 1] > h1_pdi[i - 1]
            sig = 0

            if cfg[0] in ("A", "B", "E") and (not use_sess or (6 <= hr <= 19)):
                if adx[i - 1] >= 20.0 and er[i - 1] >= 0.22 and h1_er[i - 1] >= 0.18:
                    # Deep EMA21-50 zone pullback
                    dip_b = min(lows[i - 1], lows[i - 2]) <= ema21[i - 1] and closes[i - 1] > ema50[i - 1]
                    dip_s = max(highs[i - 1], highs[i - 2]) >= ema21[i - 1] and closes[i - 1] < ema50[i - 1]
                    if h1_bull and dip_b and closes[i - 1] > ema9[i - 1] and closes[i - 1] > opens[i - 1] and pdi[i - 1] > mdi[i - 1]:
                        sig = 1
                    elif h1_bear and dip_s and closes[i - 1] < ema9[i - 1] and closes[i - 1] < opens[i - 1] and mdi[i - 1] > pdi[i - 1]:
                        sig = -1

            if sig == 0 and cfg[0] in ("A", "B", "D", "E") and (not use_sess or (7 <= hr <= 19)):
                if atr_ratio[i - 1] >= 1.12 and adx[i - 1] >= 20.0:
                    if closes[i - 1] > dhi[i - 1] and h1_bull and pdi[i - 1] > mdi[i - 1]:
                        sig = 1
                    elif closes[i - 1] < dlo[i - 1] and h1_bear and mdi[i - 1] > pdi[i - 1]:
                        sig = -1

            if sig == 0 and cfg[0] in ("C", "D", "E"):
                if adx[i - 1] < 19.0 and h1_adx[i - 1] < 21.0 and atr_ratio[i - 1] < 1.12:
                    if z[i - 2] <= -1.65 and z[i - 1] > -1.35 and rsi[i - 1] < 45.0 and closes[i - 1] > opens[i - 1]:
                        sig = 1
                    elif z[i - 2] >= 1.65 and z[i - 1] < 1.35 and rsi[i - 1] > 55.0 and closes[i - 1] < opens[i - 1]:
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
        print(f"  {cfg:30s} -> {metrics(arr)}")


def main() -> None:
    h1 = load_tf("USDJPY", "H1")
    h4 = resample_ohlcv(h1, "4h")
    m5 = load_tf("USDJPY", "M5")
    m15 = load_tf("USDJPY", "M15")

    m5_m = merge_htf(m5, h1)
    m15_m = merge_htf(m15, h1)
    h1_m = merge_htf(h1, h4)

    mid = m5_m.index[len(m5_m) // 2]
    eval_usdjpy_variants(m5_m[m5_m.index < mid], 0.015, "M5 H1")
    eval_usdjpy_variants(m5_m[m5_m.index >= mid], 0.015, "M5 H2")
    eval_usdjpy_variants(m15_m, 0.015, "M15 ALL")
    eval_usdjpy_variants(h1_m[h1_m.index >= pd.Timestamp("2025-07-01", tz="UTC")], 0.015, "H1 OOS")


if __name__ == "__main__":
    main()
