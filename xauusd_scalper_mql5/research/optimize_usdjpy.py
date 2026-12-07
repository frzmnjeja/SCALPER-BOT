"""Dedicated calibration & walk-forward test for USDJPY and XAUUSD with realistic breakeven/session/timeframe controls."""

from __future__ import annotations

from pathlib import Path
import numpy as np
import pandas as pd

from optimize_regime_rules import load_tf, merge_htf
from train_adaptive_models import resample_ohlcv


def eval_usdjpy_matrix(sym: str, spread: float) -> None:
    h1 = load_tf(sym, "H1")
    h4 = resample_ohlcv(h1, "4h")

    for tf, htf in [("M5", h1), ("M15", h1), ("H1", h4)]:
        ltf = load_tf(sym, tf)
        d = merge_htf(ltf, htf)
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

        print(f"\n=== {sym} {tf} MATRIX (n={n:,}, spread={spread}) ===")
        for cfg_name, sl_m, tp_m, be_r, min_sp_mult, sess_mode, pb_mode in [
            ("Trend+Brk NoBE 1.6:2.8", 1.6, 2.8, 0.0, 5.0, "ldn_ny", "trend_brk"),
            ("Trend+Brk BE1.2 1.6:2.8", 1.6, 2.8, 1.2, 5.0, "ldn_ny", "trend_brk"),
            ("TrendOnly BE1.1 1.6:2.6", 1.6, 2.6, 1.1, 5.0, "ldn_ny", "trend"),
            ("BrkOnly BE1.1 1.6:2.6", 1.6, 2.6, 1.1, 5.0, "ldn_ny", "brk"),
            ("TokyoRange BE1.0 1.5:2.2", 1.5, 2.2, 1.0, 4.5, "tokyo", "range"),
            ("AllRange NoBE 1.5:2.2", 1.5, 2.2, 0.0, 4.5, "24h", "range"),
            ("DualPlaybook LDN_NY+Tokyo", 1.6, 2.6, 1.2, 5.0, "dual", "dual"),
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
                            res.append((sl - entry - spread) / init_risk)
                            in_pos = 0
                            continue
                        if highs[i] >= tp:
                            res.append((tp - entry - spread) / init_risk)
                            in_pos = 0
                            continue
                        if be_r > 0 and not be_moved and (highs[i] - entry) >= be_r * init_risk:
                            sl = max(sl, entry + spread * 1.1)
                            be_moved = True
                        if bars_held >= 48:
                            res.append((closes[i] - entry - spread) / init_risk)
                            in_pos = 0
                            continue
                    else:
                        if highs[i] >= sl:
                            res.append((entry - sl - spread) / init_risk)
                            in_pos = 0
                            continue
                        if lows[i] <= tp:
                            res.append((entry - tp - spread) / init_risk)
                            in_pos = 0
                            continue
                        if be_r > 0 and not be_moved and (entry - lows[i]) >= be_r * init_risk:
                            sl = min(sl, entry - spread * 1.1)
                            be_moved = True
                        if bars_held >= 48:
                            res.append((entry - closes[i] - spread) / init_risk)
                            in_pos = 0
                            continue

                if in_pos != 0:
                    continue
                hr = int(hours[i])
                if hr in (22, 23):
                    continue
                if sess_mode == "ldn_ny" and not (7 <= hr <= 19):
                    continue
                if sess_mode == "tokyo" and not (0 <= hr <= 6):
                    continue

                cur_atr = atr[i - 1]
                if cur_atr <= 0 or (cur_atr * sl_m) < (spread * min_sp_mult):
                    continue
                if (highs[i - 1] - lows[i - 1]) > cur_atr * 2.4:
                    continue

                h1_bull = h1_c[i - 1] > h1_e50[i - 1] and h1_e50[i - 1] > h1_e200[i - 1] and h1_pdi[i - 1] > h1_mdi[i - 1]
                h1_bear = h1_c[i - 1] < h1_e50[i - 1] and h1_e50[i - 1] < h1_e200[i - 1] and h1_mdi[i - 1] > h1_pdi[i - 1]
                h1_trend = h1_adx[i - 1] >= 20.0 and h1_er[i - 1] >= 0.20

                sig = 0
                pb_bull = min(rsi[i - 2], rsi[i - 3], rsi[i - 4]) <= 49.0
                pb_bear = max(rsi[i - 2], rsi[i - 3], rsi[i - 4]) >= 51.0

                use_trend = pb_mode in ("trend", "trend_brk") or (pb_mode == "dual" and (7 <= hr <= 19))
                use_brk = pb_mode in ("brk", "trend_brk") or (pb_mode == "dual" and (7 <= hr <= 19))
                use_range = pb_mode == "range" or (pb_mode == "dual" and (0 <= hr <= 6))

                if use_trend and adx[i - 1] >= 20.0 and er[i - 1] >= 0.22 and h1_trend:
                    if h1_bull and closes[i - 1] > ema21[i - 1] and ema9[i - 1] > ema21[i - 1] and pb_bull and rsi[i - 2] <= 54.0 and rsi[i - 1] > 54.0 and closes[i - 1] > opens[i - 1]:
                        sig = 1
                    elif h1_bear and closes[i - 1] < ema21[i - 1] and ema9[i - 1] < ema21[i - 1] and pb_bear and rsi[i - 2] >= 46.0 and rsi[i - 1] < 46.0 and closes[i - 1] < opens[i - 1]:
                        sig = -1

                if sig == 0 and use_brk and atr_ratio[i - 1] >= 1.12 and adx[i - 1] >= 20.0:
                    if closes[i - 1] > dhi[i - 1] and h1_bull and pdi[i - 1] > mdi[i - 1]:
                        sig = 1
                    elif closes[i - 1] < dlo[i - 1] and h1_bear and mdi[i - 1] > pdi[i - 1]:
                        sig = -1

                if sig == 0 and use_range and adx[i - 1] < 19.0 and h1_adx[i - 1] < 22.0 and atr_ratio[i - 1] < 1.15:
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
            if len(arr) == 0:
                print(f"  {cfg_name:26s} -> 0 trades")
                continue
            w = arr[arr > 0.1].sum()
            l = abs(arr[arr < -0.05].sum())
            win_real = float((arr > 0.1).mean() * 100)
            pf = round(float(w / max(l, 1e-9)), 2)
            print(f"  {cfg_name:26s} -> n={len(arr):3d} realWin={win_real:5.1f}% PF={pf:5.2f} Exp={arr.mean():+.3f}R Tot={arr.sum():+6.2f}R")


def main() -> None:
    eval_usdjpy_matrix("USDJPY", 0.015)
    eval_usdjpy_matrix("XAUUSD", 0.25)


if __name__ == "__main__":
    main()
