"""Validate the final Dual-Pair Adaptive architecture (EMA-Zone Pullback + Breakout +
Tokyo-Only USDJPY Range + ML Confidence Gate) across 10y D1, 2.5y H1, and 60d M5/M15."""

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


def run_symbol_eval(sym: str, spread: float, allow_tokyo_range: bool) -> dict:
    h1 = load_tf(sym, "H1")
    h4 = resample_ohlcv(h1, "4h")
    m5 = load_tf(sym, "M5")
    m15 = load_tf(sym, "M15")

    datasets = {
        "H1": merge_htf(h1, h4),
        "M15": merge_htf(m15, h1),
        "M5": merge_htf(m5, h1),
    }

    def extract(d: pd.DataFrame) -> pd.DataFrame:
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
        times = d.index

        rows = []
        n = len(d)
        cooldown_until = -1
        for i in range(5, n - 50):
            if i < cooldown_until:
                continue
            hr = int(hours[i])
            if hr in (21, 22, 23):
                continue

            cur_atr = float(atr[i - 1])
            sl_m, tp_m, be_r = 1.6, 2.7, 1.05
            if cur_atr <= 0 or (cur_atr * sl_m) < (spread * 4.2):
                continue
            if (highs[i - 1] - lows[i - 1]) > cur_atr * 2.4:
                continue

            h1_bull = h1_c[i - 1] > h1_e50[i - 1] and h1_e50[i - 1] > h1_e200[i - 1] and h1_pdi[i - 1] > h1_mdi[i - 1]
            h1_bear = h1_c[i - 1] < h1_e50[i - 1] and h1_e50[i - 1] < h1_e200[i - 1] and h1_mdi[i - 1] > h1_pdi[i - 1]

            sig = 0
            regime_tag = ""

            # 1. Trend EMA-Zone Pullback + Rejection (Active Liquidity 06:00-20:00 UTC)
            if (6 <= hr <= 20) and adx[i - 1] >= 19.0 and h1_adx[i - 1] >= 18.0:
                dipped_to_value_bull = (
                    lows[i - 1] <= ema21[i - 1] * 1.0005 or lows[i - 2] <= ema21[i - 2] * 1.0005
                ) and min(rsi[i - 2], rsi[i - 3]) <= 52.0
                if (
                    h1_bull
                    and closes[i - 1] > ema21[i - 1]
                    and ema9[i - 1] > ema21[i - 1]
                    and dipped_to_value_bull
                    and closes[i - 1] > ema9[i - 1]
                    and closes[i - 1] > opens[i - 1]
                    and pdi[i - 1] > mdi[i - 1]
                    and rsi[i - 1] < 68.0
                ):
                    sig, regime_tag = 1, "trend_pullback"

                dipped_to_value_bear = (
                    highs[i - 1] >= ema21[i - 1] * 0.9995 or highs[i - 2] >= ema21[i - 2] * 0.9995
                ) and max(rsi[i - 2], rsi[i - 3]) >= 48.0
                if (
                    sig == 0
                    and h1_bear
                    and closes[i - 1] < ema21[i - 1]
                    and ema9[i - 1] < ema21[i - 1]
                    and dipped_to_value_bear
                    and closes[i - 1] < ema9[i - 1]
                    and closes[i - 1] < opens[i - 1]
                    and mdi[i - 1] > pdi[i - 1]
                    and rsi[i - 1] > 32.0
                ):
                    sig, regime_tag = -1, "trend_pullback"

            # 2. Volatility Expansion Breakout (London/NY 07:00-19:00 UTC)
            if sig == 0 and (7 <= hr <= 19) and atr_ratio[i - 1] >= 1.08 and adx[i - 1] >= 20.0:
                if closes[i - 1] > dhi[i - 1] and h1_bull and pdi[i - 1] > mdi[i - 1]:
                    sig, regime_tag = 1, "vol_breakout"
                    sl_m, tp_m = 1.6, 2.8
                elif closes[i - 1] < dlo[i - 1] and h1_bear and mdi[i - 1] > pdi[i - 1]:
                    sig, regime_tag = -1, "vol_breakout"
                    sl_m, tp_m = 1.6, 2.8

            # 3. Tokyo Quiet Range Mean-Reversion (USDJPY only, 00:00-06:00 UTC)
            if sig == 0 and allow_tokyo_range and (0 <= hr <= 6) and adx[i - 1] < 19.0 and h1_adx[i - 1] < 22.0 and atr_ratio[i - 1] < 1.12:
                if z[i - 2] <= -1.6 and z[i - 1] > -1.35 and rsi[i - 1] < 45.0 and closes[i - 1] > opens[i - 1]:
                    sig, regime_tag = 1, "tokyo_range"
                    sl_m, tp_m, be_r = 1.5, 2.2, 0.95
                elif z[i - 2] >= 1.6 and z[i - 1] < 1.35 and rsi[i - 1] > 55.0 and closes[i - 1] < opens[i - 1]:
                    sig, regime_tag = -1, "tokyo_range"
                    sl_m, tp_m, be_r = 1.5, 2.2, 0.95

            if sig == 0:
                continue

            entry = float(opens[i])
            init_risk = cur_atr * sl_m
            sl = entry - sig * init_risk
            tp = entry + sig * (cur_atr * tp_m)
            be_moved = False
            pnl_r = 0.0
            exit_bar = i + 47
            for k in range(i, min(i + 48, n)):
                if sig == 1:
                    if lows[k] <= sl:
                        pnl_r = (sl - entry - spread) / init_risk
                        exit_bar = k
                        break
                    if highs[k] >= tp:
                        pnl_r = (tp - entry - spread) / init_risk
                        exit_bar = k
                        break
                    if not be_moved and (highs[k] - entry) >= be_r * init_risk:
                        sl = max(sl, entry + spread * 1.15)
                        be_moved = True
                else:
                    if highs[k] >= sl:
                        pnl_r = (entry - sl - spread) / init_risk
                        exit_bar = k
                        break
                    if lows[k] <= tp:
                        pnl_r = (entry - tp - spread) / init_risk
                        exit_bar = k
                        break
                    if not be_moved and (entry - lows[k]) >= be_r * init_risk:
                        sl = min(sl, entry - spread * 1.15)
                        be_moved = True
            else:
                last_c = float(closes[min(i + 47, n - 1)])
                pnl_r = (sig * (last_c - entry) - spread) / init_risk

            cooldown_until = exit_bar + 1
            body_ratio = abs(closes[i - 1] - opens[i - 1]) / max(highs[i - 1] - lows[i - 1], 1e-9)
            ema_dist_atr = sig * (closes[i - 1] - ema21[i - 1]) / cur_atr
            di_spread = sig * (pdi[i - 1] - mdi[i - 1])
            h1_di_spread = sig * (h1_pdi[i - 1] - h1_mdi[i - 1])
            london_ny = 1.0 if (7 <= hr <= 18) else 0.0

            rows.append({
                "time": times[i], "regime": regime_tag, "pnl_r": float(pnl_r),
                "win": 1 if pnl_r > 0.05 else 0,
                "adx": float(adx[i - 1]), "er": float(er[i - 1]), "atr_ratio": float(atr_ratio[i - 1]),
                "h1_adx": float(h1_adx[i - 1]), "h1_er": float(h1_er[i - 1]),
                "body_ratio": float(body_ratio), "ema_dist_atr": float(ema_dist_atr),
                "di_spread": float(di_spread), "h1_di_spread": float(h1_di_spread),
                "london_ny": london_ny,
                "is_range": 1.0 if regime_tag == "tokyo_range" else 0.0,
                "is_breakout": 1.0 if regime_tag == "vol_breakout" else 0.0,
            })
        return pd.DataFrame(rows)

    tr_h1 = extract(datasets["H1"])
    tr_m15 = extract(datasets["M15"])
    tr_m5 = extract(datasets["M5"])

    feat_cols = [
        "adx", "er", "atr_ratio", "h1_adx", "h1_er",
        "body_ratio", "ema_dist_atr", "di_spread", "h1_di_spread",
        "london_ny", "is_range", "is_breakout",
    ]
    split_h1 = pd.Timestamp("2025-07-01", tz="UTC")
    tr_is = tr_h1[tr_h1["time"] < split_h1]
    tr_oos = tr_h1[tr_h1["time"] >= split_h1]
    m5_mid = tr_m5["time"].median() if not tr_m5.empty else pd.Timestamp.now(tz="UTC")
    tr_m5_1 = tr_m5[tr_m5["time"] < m5_mid]
    tr_m5_2 = tr_m5[tr_m5["time"] >= m5_mid]

    train_df = pd.concat([tr_is, tr_m5_1], ignore_index=True)
    scaler = StandardScaler()
    X_tr = scaler.fit_transform(train_df[feat_cols].to_numpy())
    clf = LogisticRegression(C=0.12, max_iter=1000, random_state=42).fit(X_tr, train_df["win"].to_numpy())

    print(f"\n================ FINAL ARCHITECTURE: {sym} (tokyo_range={allow_tokyo_range}) ================")
    for lbl, sub in [("H1-IS", tr_is), ("H1-OOS", tr_oos), ("M15-ALL", tr_m15), ("M5-H1", tr_m5_1), ("M5-OOS-H2", tr_m5_2)]:
        if sub.empty:
            print(f"  {lbl:9s}: empty")
            continue
        p = clf.predict_proba(scaler.transform(sub[feat_cols].to_numpy()))[:, 1]
        auc = roc_auc_score(sub["win"], p) if len(sub["win"].unique()) > 1 else 0.5
        print(f"  {lbl:9s} (AUC={auc:.3f}) | ALL: {metrics(sub['pnl_r'].to_numpy())} | P>=0.48: {metrics(sub.loc[p>=0.48,'pnl_r'].to_numpy())}")

    w_raw = clf.coef_[0] / scaler.scale_
    b_raw = float(clf.intercept_[0] - np.sum(clf.coef_[0] * scaler.mean_ / scaler.scale_))
    return {"symbol": sym, "features": feat_cols, "weights_raw": [round(float(x), 8) for x in w_raw], "bias_raw": round(b_raw, 8)}


def main() -> None:
    out = {
        "XAUUSD": run_symbol_eval("XAUUSD", 0.25, allow_tokyo_range=False),
        "USDJPY": run_symbol_eval("USDJPY", 0.015, allow_tokyo_range=True),
    }
    (RESEARCH_DIR / "final_models.json").write_text(json.dumps(out, indent=2), encoding="utf-8")


if __name__ == "__main__":
    main()
