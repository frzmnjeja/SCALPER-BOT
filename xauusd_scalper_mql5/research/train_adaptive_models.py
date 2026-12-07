"""Train & validate lightweight walk-forward regime & setup-quality scoring models
for XAUUSD and USDJPY, then export exact MQL5 constants (.mqh)."""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np
import pandas as pd
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import roc_auc_score
from sklearn.preprocessing import StandardScaler

from analyze_10yr_regimes import add_indicators
from optimize_regime_rules import load_tf, merge_htf

RESEARCH_DIR = Path(__file__).parent
DATA_DIR = RESEARCH_DIR / "data"


def resample_ohlcv(df: pd.DataFrame, rule: str) -> pd.DataFrame:
    agg = {"Open": "first", "High": "max", "Low": "min", "Close": "last"}
    if "Volume" in df.columns:
        agg["Volume"] = "sum"
    return df.resample(rule).agg(agg).dropna(subset=["Open", "High", "Low", "Close"])


def extract_candidate_trades(
    d: pd.DataFrame,
    spread_cost: float,
    sl_atr: float = 1.5,
    tp_atr: float = 2.4,
    be_r: float = 0.85,
    allow_range: bool = True,
) -> pd.DataFrame:
    """Generate all rule-based candidate setups with exact forward simulated R-outcomes (zero leakage)."""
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
    for i in range(5, n - 50):
        hr = int(hours[i])
        if hr in (22, 23):
            continue
        cur_atr = float(atr[i - 1])
        if cur_atr <= 0 or (cur_atr * sl_atr) < (spread_cost * 3.5):
            continue
        if (highs[i - 1] - lows[i - 1]) > cur_atr * 2.5:
            continue

        h1_bull = h1_c[i - 1] > h1_e50[i - 1] and h1_e50[i - 1] > h1_e200[i - 1] and h1_pdi[i - 1] > h1_mdi[i - 1]
        h1_bear = h1_c[i - 1] < h1_e50[i - 1] and h1_e50[i - 1] < h1_e200[i - 1] and h1_mdi[i - 1] > h1_pdi[i - 1]
        h1_dir_match = 0
        if h1_bull:
            h1_dir_match = 1
        elif h1_bear:
            h1_dir_match = -1

        pb_bull = min(rsi[i - 2], rsi[i - 3], rsi[i - 4]) <= 50.0
        pb_bear = max(rsi[i - 2], rsi[i - 3], rsi[i - 4]) >= 50.0

        sig = 0
        setup_type = ""  # trend / range / breakout

        # 1. Trend Pullback (with HTF direction & relaxed pullback)
        if adx[i - 1] >= 18.0:
            if (
                h1_bull
                and closes[i - 1] > ema50[i - 1]
                and ema9[i - 1] >= ema21[i - 1]
                and pb_bull
                and rsi[i - 2] <= 55.0
                and rsi[i - 1] > 55.0
                and closes[i - 1] > opens[i - 1]
            ):
                sig, setup_type = 1, "trend"
            elif (
                h1_bear
                and closes[i - 1] < ema50[i - 1]
                and ema9[i - 1] <= ema21[i - 1]
                and pb_bear
                and rsi[i - 2] >= 45.0
                and rsi[i - 1] < 45.0
                and closes[i - 1] < opens[i - 1]
            ):
                sig, setup_type = -1, "trend"

        # 2. Volatility Squeeze / Breakout (aligned with HTF)
        if sig == 0 and atr_ratio[i - 1] >= 1.10 and adx[i - 1] >= 18.0:
            if closes[i - 1] > dhi[i - 1] and h1_bull and pdi[i - 1] > mdi[i - 1]:
                sig, setup_type = 1, "breakout"
            elif closes[i - 1] < dlo[i - 1] and h1_bear and mdi[i - 1] > pdi[i - 1]:
                sig, setup_type = -1, "breakout"

        # 3. Range Mean-Reversion (when BOTH LTF and HTF are low ADX)
        if sig == 0 and allow_range and adx[i - 1] < 19.0 and h1_adx[i - 1] < 22.0 and atr_ratio[i - 1] < 1.15:
            if z[i - 2] <= -1.6 and z[i - 1] > -1.4 and rsi[i - 1] < 45.0 and closes[i - 1] > opens[i - 1]:
                sig, setup_type = 1, "range"
            elif z[i - 2] >= 1.6 and z[i - 1] < 1.4 and rsi[i - 1] > 55.0 and closes[i - 1] < opens[i - 1]:
                sig, setup_type = -1, "range"

        if sig == 0:
            continue

        # Simulate forward outcome cleanly bar-by-bar from open[i]
        entry = float(opens[i])
        init_risk = cur_atr * sl_atr
        sl = entry - sig * init_risk
        tp = entry + sig * (cur_atr * tp_atr)
        be_moved = False
        pnl_r = 0.0
        for k in range(i, min(i + 48, n)):
            if sig == 1:
                if lows[k] <= sl:
                    pnl_r = (sl - entry - spread_cost) / init_risk
                    break
                if highs[k] >= tp:
                    pnl_r = (tp - entry - spread_cost) / init_risk
                    break
                if not be_moved and (highs[k] - entry) >= be_r * init_risk:
                    sl = max(sl, entry + spread_cost * 1.1)
                    be_moved = True
            else:
                if highs[k] >= sl:
                    pnl_r = (entry - sl - spread_cost) / init_risk
                    break
                if lows[k] <= tp:
                    pnl_r = (entry - tp - spread_cost) / init_risk
                    break
                if not be_moved and (entry - lows[k]) >= be_r * init_risk:
                    sl = min(sl, entry - spread_cost * 1.1)
                    be_moved = True
        else:
            last_c = float(closes[min(i + 47, n - 1)])
            pnl_r = (sig * (last_c - entry) - spread_cost) / init_risk

        # Build strictly causal features from closed bar i-1 and closed H1
        body_ratio = abs(closes[i - 1] - opens[i - 1]) / max(highs[i - 1] - lows[i - 1], 1e-9)
        ema_dist_atr = sig * (closes[i - 1] - ema21[i - 1]) / cur_atr
        di_spread = sig * (pdi[i - 1] - mdi[i - 1])
        h1_di_spread = sig * (h1_pdi[i - 1] - h1_mdi[i - 1])
        london_ny = 1.0 if (7 <= hr <= 18) else 0.0

        rows.append(
            {
                "time": times[i],
                "sig": sig,
                "setup_type": setup_type,
                "adx": float(adx[i - 1]),
                "er": float(er[i - 1]),
                "atr_ratio": float(atr_ratio[i - 1]),
                "h1_adx": float(h1_adx[i - 1]),
                "h1_er": float(h1_er[i - 1]),
                "body_ratio": float(body_ratio),
                "ema_dist_atr": float(ema_dist_atr),
                "di_spread": float(di_spread),
                "h1_di_spread": float(h1_di_spread),
                "london_ny": london_ny,
                "is_range": 1.0 if setup_type == "range" else 0.0,
                "is_breakout": 1.0 if setup_type == "breakout" else 0.0,
                "pnl_r": float(pnl_r),
                "win": 1 if pnl_r > 0 else 0,
            }
        )

    return pd.DataFrame(rows)


def metrics(arr: np.ndarray) -> dict[str, float]:
    if len(arr) == 0:
        return {"n": 0, "win%": 0.0, "pf": 0.0, "exp_r": 0.0, "tot_r": 0.0}
    w = arr[arr > 0].sum()
    l = abs(arr[arr <= 0].sum())
    return {
        "n": int(len(arr)),
        "win%": round(float((arr > 0).mean() * 100), 1),
        "pf": round(float(w / max(l, 1e-9)), 2),
        "exp_r": round(float(arr.mean()), 3),
        "tot_r": round(float(arr.sum()), 2),
    }


def train_and_export(sym: str, spread: float, allow_range: bool) -> dict:
    h1 = load_tf(sym, "H1")
    h4 = resample_ohlcv(h1, "4h")
    m5 = load_tf(sym, "M5")

    h1_merged = merge_htf(h1, h4)
    m5_merged = merge_htf(m5, h1)

    df_h1_tr = extract_candidate_trades(h1_merged, spread, allow_range=allow_range)
    df_m5_tr = extract_candidate_trades(m5_merged, spread, allow_range=allow_range)

    # Combine H1 + M5 (train strictly on older half of H1, validate on OOS H1 + M5!)
    split_h1 = pd.Timestamp("2025-07-01", tz="UTC")
    tr_is = df_h1_tr[df_h1_tr["time"] < split_h1].copy()
    tr_oos_h1 = df_h1_tr[df_h1_tr["time"] >= split_h1].copy()
    m5_mid = df_m5_tr["time"].median() if not df_m5_tr.empty else pd.Timestamp.now(tz="UTC")
    tr_m5_1 = df_m5_tr[df_m5_tr["time"] < m5_mid].copy()
    tr_m5_2 = df_m5_tr[df_m5_tr["time"] >= m5_mid].copy()

    feat_cols = [
        "adx", "er", "atr_ratio", "h1_adx", "h1_er",
        "body_ratio", "ema_dist_atr", "di_spread", "h1_di_spread",
        "london_ny", "is_range", "is_breakout",
    ]

    # Combine H1 IS + M5 first half for training; evaluate purely OOS on H1 OOS + M5 second half!
    train_df = pd.concat([tr_is, tr_m5_1], ignore_index=True)
    scaler = StandardScaler()
    X_tr = scaler.fit_transform(train_df[feat_cols].to_numpy())
    y_tr = train_df["win"].to_numpy()

    clf = LogisticRegression(C=0.15, max_iter=1000, random_state=42)
    clf.fit(X_tr, y_tr)

    print(f"\n================ {sym} ML WALK-FORWARD (allow_range={allow_range}) ================")
    for name, sub in [("H1-OOS", tr_oos_h1), ("M5-H1", tr_m5_1), ("M5-OOS-H2", tr_m5_2)]:
        if sub.empty:
            continue
        p = clf.predict_proba(scaler.transform(sub[feat_cols].to_numpy()))[:, 1]
        auc = roc_auc_score(sub["win"], p) if len(sub["win"].unique()) > 1 else 0.5
        raw_m = metrics(sub["pnl_r"].to_numpy())
        p50_m = metrics(sub.loc[p >= 0.50, "pnl_r"].to_numpy())
        p55_m = metrics(sub.loc[p >= 0.55, "pnl_r"].to_numpy())
        print(f"  {name:9s} (AUC={auc:.3f}) | ALL: {raw_m} | P>=0.50: {p50_m} | P>=0.55: {p55_m}")

    # Convert scaler + linear weights into raw feature weights: w_raw = coef / scale, b_raw = intercept - sum(coef * mean / scale)
    w_std = clf.coef_[0]
    w_raw = w_std / scaler.scale_
    b_raw = float(clf.intercept_[0] - np.sum(w_std * scaler.mean_ / scaler.scale_))

    return {
        "symbol": sym,
        "allow_range": allow_range,
        "features": feat_cols,
        "weights_raw": [round(float(x), 8) for x in w_raw],
        "bias_raw": round(b_raw, 8),
    }


def main() -> None:
    models = {}
    for sym, sp, rng in [
        ("XAUUSD", 0.25, True),
        ("USDJPY", 0.015, True),
        ("USDJPY", 0.015, False),
    ]:
        key = f"{sym}_{'rng' if rng else 'norng'}"
        models[key] = train_and_export(sym, sp, rng)

    out_json = RESEARCH_DIR / "calibrated_models.json"
    out_json.write_text(json.dumps(models, indent=2), encoding="utf-8")
    print(f"\nSaved calibrated models -> {out_json}")


if __name__ == "__main__":
    main()
