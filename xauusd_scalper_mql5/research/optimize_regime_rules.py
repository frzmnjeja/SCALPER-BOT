"""Ablation & walk-forward optimization across Trend, Range, and Breakout sub-playbooks
with higher-timeframe (H1) alignment and Spread-to-ATR efficiency guard."""

from __future__ import annotations

from pathlib import Path

import numpy as np
import pandas as pd

from analyze_10yr_regimes import add_indicators

DATA_DIR = Path(__file__).parent / "data"


def load_tf(symbol: str, tf: str) -> pd.DataFrame:
    df = pd.read_csv(DATA_DIR / f"{symbol}_{tf}.csv", index_col=0, parse_dates=True)
    df.index = pd.to_datetime(df.index, utc=True)
    return df


def merge_htf(df_ltf: pd.DataFrame, df_h1: pd.DataFrame) -> pd.DataFrame:
    """Attach closed H1 macro trend & regime features onto LTF bars without lookahead."""
    h1 = add_indicators(df_h1).copy()
    # Shift H1 by 1 full bar so LTF only sees COMPLETED H1 bars (zero lookahead!)
    h1_closed = h1[["Close", "ema21", "ema50", "ema200", "adx14", "er20", "rsi14", "atr14", "plus_di", "minus_di"]].shift(1)
    h1_closed.columns = [f"h1_{c}" for c in h1_closed.columns]

    ltf = add_indicators(df_ltf).copy()
    merged = pd.merge_asof(
        ltf.sort_index(),
        h1_closed.sort_index(),
        left_index=True,
        right_index=True,
        direction="backward",
    )
    return merged.dropna()


def simulate_playbook(
    d: pd.DataFrame,
    playbook: str,
    spread_cost: float,
    sl_atr: float = 1.6,
    tp_atr: float = 2.6,
    be_r: float = 0.0,
    trail_atr: float = 0.0,
    min_atr_spread_mult: float = 4.0,
    session_filter: bool = True,
) -> dict[str, float]:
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

    in_pos = 0
    entry = sl = tp = init_risk = 0.0
    be_moved = False
    bars_held = 0
    results_r: list[float] = []

    for i in range(5, len(d) - 1):
        if in_pos != 0:
            bars_held += 1
            if in_pos == 1:
                if lows[i] <= sl:
                    results_r.append((sl - entry - spread_cost) / init_risk)
                    in_pos = 0
                    continue
                if highs[i] >= tp:
                    results_r.append((tp - entry - spread_cost) / init_risk)
                    in_pos = 0
                    continue
                if be_r > 0 and not be_moved and (highs[i] - entry) >= be_r * init_risk:
                    sl = max(sl, entry + spread_cost * 1.1)
                    be_moved = True
                if trail_atr > 0 and be_moved:
                    cand = highs[i] - trail_atr * atr[i]
                    if cand > sl and cand < closes[i]:
                        sl = cand
                if bars_held >= 48:
                    results_r.append((closes[i] - entry - spread_cost) / init_risk)
                    in_pos = 0
                    continue
            else:
                if highs[i] >= sl:
                    results_r.append((entry - sl - spread_cost) / init_risk)
                    in_pos = 0
                    continue
                if lows[i] <= tp:
                    results_r.append((entry - tp - spread_cost) / init_risk)
                    in_pos = 0
                    continue
                if be_r > 0 and not be_moved and (entry - lows[i]) >= be_r * init_risk:
                    sl = min(sl, entry - spread_cost * 1.1)
                    be_moved = True
                if trail_atr > 0 and be_moved:
                    cand = lows[i] + trail_atr * atr[i]
                    if cand < sl and cand > closes[i]:
                        sl = cand
                if bars_held >= 48:
                    results_r.append((entry - closes[i] - spread_cost) / init_risk)
                    in_pos = 0
                    continue

        if in_pos != 0:
            continue

        # Rollover freeze & session quality
        hr = hours[i]
        if hr == 22 or hr == 23:
            continue
        if session_filter and not (7 <= hr <= 20):
            continue

        cur_atr = atr[i - 1]
        if cur_atr <= 0:
            continue
        # Spread-to-ATR efficiency guard (don't trade when SL is eaten by spread!)
        if (cur_atr * sl_atr) < (spread_cost * min_atr_spread_mult):
            continue
        # Shock freeze
        if (highs[i - 1] - lows[i - 1]) > cur_atr * 2.4:
            continue

        h1_bull = h1_c[i - 1] > h1_e50[i - 1] and h1_e50[i - 1] > h1_e200[i - 1] and h1_pdi[i - 1] > h1_mdi[i - 1]
        h1_bear = h1_c[i - 1] < h1_e50[i - 1] and h1_e50[i - 1] < h1_e200[i - 1] and h1_mdi[i - 1] > h1_pdi[i - 1]
        h1_trending = h1_adx[i - 1] >= 20.0 and h1_er[i - 1] >= 0.22

        sig = 0
        pb_bull = min(rsi[i - 2], rsi[i - 3], rsi[i - 4]) <= 49.0
        pb_bear = max(rsi[i - 2], rsi[i - 3], rsi[i - 4]) >= 51.0

        if playbook in ("trend", "combined"):
            if adx[i - 1] >= 20.0 and h1_trending:
                if (
                    h1_bull
                    and closes[i - 1] > ema50[i - 1]
                    and ema9[i - 1] > ema21[i - 1]
                    and pdi[i - 1] > mdi[i - 1]
                    and pb_bull
                    and rsi[i - 2] <= 54.0
                    and rsi[i - 1] > 54.0
                    and closes[i - 1] > opens[i - 1]
                ):
                    sig = 1
                elif (
                    h1_bear
                    and closes[i - 1] < ema50[i - 1]
                    and ema9[i - 1] < ema21[i - 1]
                    and mdi[i - 1] > pdi[i - 1]
                    and pb_bear
                    and rsi[i - 2] >= 46.0
                    and rsi[i - 1] < 46.0
                    and closes[i - 1] < opens[i - 1]
                ):
                    sig = -1

        if sig == 0 and playbook in ("range", "combined"):
            # Range mean reversion ONLY when BOTH LTF & H1 are non-trending!
            if adx[i - 1] < 19.0 and h1_adx[i - 1] < 22.0 and atr_ratio[i - 1] < 1.15:
                if z[i - 2] <= -1.7 and z[i - 1] > -1.4 and rsi[i - 1] < 45.0 and closes[i - 1] > opens[i - 1]:
                    sig = 1
                elif z[i - 2] >= 1.7 and z[i - 1] < 1.4 and rsi[i - 1] > 55.0 and closes[i - 1] < opens[i - 1]:
                    sig = -1

        if sig == 0 and playbook in ("breakout", "combined"):
            # Volatility squeeze expansion aligned with H1 macro direction
            if atr_ratio[i - 1] >= 1.12 and adx[i - 1] > adx[i - 2] and adx[i - 1] >= 18.0:
                if closes[i - 1] > dhi[i - 1] and h1_bull and pdi[i - 1] > mdi[i - 1]:
                    sig = 1
                elif closes[i - 1] < dlo[i - 1] and h1_bear and mdi[i - 1] > pdi[i - 1]:
                    sig = -1

        if sig != 0:
            in_pos = sig
            entry = opens[i]
            init_risk = cur_atr * sl_atr
            reward = cur_atr * tp_atr
            sl = entry - sig * init_risk
            tp = entry + sig * reward
            be_moved = False
            bars_held = 0

    n = len(results_r)
    if n == 0:
        return {"trades": 0, "win_rate": 0.0, "pf": 0.0, "exp_r": 0.0, "total_r": 0.0, "max_dd_r": 0.0}
    arr = np.array(results_r)
    wins = arr[arr > 0]
    losses = arr[arr <= 0]
    gross_win = wins.sum() if len(wins) else 0.0
    gross_loss = abs(losses.sum()) if len(losses) else 1e-9
    eq = np.cumsum(arr)
    peak = np.maximum.accumulate(np.insert(eq, 0, 0.0))[1:]
    max_dd = np.max(peak - eq)
    return {
        "trades": n,
        "win_rate": round(float((arr > 0).mean() * 100), 1),
        "pf": round(float(gross_win / gross_loss), 2),
        "exp_r": round(float(arr.mean()), 3),
        "total_r": round(float(arr.sum()), 2),
        "max_dd_r": round(float(max_dd), 2),
    }


def main() -> None:
    for sym, spread in [("XAUUSD", 0.25), ("USDJPY", 0.015)]:
        h1 = load_tf(sym, "H1")
        for tf in ["M15", "M5"]:
            ltf = load_tf(sym, tf)
            merged = merge_htf(ltf, h1)
            print(f"\n================ {sym} {tf} + H1 HTF CONFLUENCE (n={len(merged):,}) ================")
            for pb in ["trend", "range", "breakout", "combined"]:
                for sl_m, tp_m, be_m in [(1.6, 2.6, 0.0), (1.8, 2.9, 1.0), (1.5, 2.4, 0.8)]:
                    res = simulate_playbook(merged, pb, spread, sl_m, tp_m, be_m, min_atr_spread_mult=4.5, session_filter=True)
                    print(f"  pb={pb:8s} sl={sl_m} tp={tp_m} be={be_m} -> {res}")


if __name__ == "__main__":
    main()
