"""10-year regime & walk-forward strategy research for XAUUSD and USDJPY."""

from __future__ import annotations

import time
import warnings
from dataclasses import dataclass
from pathlib import Path

import numpy as np
import pandas as pd
import yfinance as yf
from sklearn.cluster import KMeans
from sklearn.metrics import silhouette_score
from sklearn.preprocessing import StandardScaler

warnings.filterwarnings("ignore")

DATA_DIR = Path(__file__).parent / "data"
DATA_DIR.mkdir(exist_ok=True)


def fetch_symbol_data(yf_ticker: str, name: str) -> dict[str, pd.DataFrame]:
    """Download 10y daily, 730d hourly, and 60d M15/M5 OHLCV data with cache & retry."""
    specs = {
        "D1": {"period": "10y", "interval": "1d"},
        "H1": {"period": "730d", "interval": "1h"},
        "M15": {"period": "60d", "interval": "15m"},
        "M5": {"period": "60d", "interval": "5m"},
    }
    frames: dict[str, pd.DataFrame] = {}
    for tf, kw in specs.items():
        out_path = DATA_DIR / f"{name}_{tf}.csv"
        if out_path.exists() and out_path.stat().st_size > 1000:
            df = pd.read_csv(out_path, index_col=0, parse_dates=True)
            df.index = pd.to_datetime(df.index, utc=True)
            frames[tf] = df
            print(
                f"[{name} {tf}] cached rows={len(df):,}, start={df.index.min().date()}, end={df.index.max().date()}"
            )
            continue

        df = pd.DataFrame()
        for attempt in range(3):
            try:
                tkr = yf.Ticker(yf_ticker)
                df = tkr.history(
                    period=kw["period"],
                    interval=kw["interval"],
                    auto_adjust=False,
                )
                if df is not None and not df.empty:
                    break
            except Exception as exc:
                print(f"[{name} {tf}] attempt {attempt+1} error: {exc}")
            time.sleep(2.0 + attempt * 2.0)

        if df is None or df.empty:
            print(f"[{name} {tf}] WARNING: failed to fetch data.")
            frames[tf] = pd.DataFrame()
            continue

        if isinstance(df.columns, pd.MultiIndex):
            df.columns = [c[0] for c in df.columns]
        cols = [c for c in ["Open", "High", "Low", "Close", "Volume"] if c in df.columns]
        df = df[cols].dropna(subset=["Open", "High", "Low", "Close"])
        df = df[df["High"] > df["Low"]].copy()
        df.index = pd.to_datetime(df.index, utc=True)
        df.to_csv(out_path)
        frames[tf] = df
        print(
            f"[{name} {tf}] fetched rows={len(df):,}, start={df.index.min().date()}, end={df.index.max().date()}"
        )
        time.sleep(1.0)
    return frames


def add_indicators(df: pd.DataFrame) -> pd.DataFrame:
    """Compute EMA, RSI, ATR, ADX, Bollinger Z-score, and volatility ratios."""
    out = df.copy()
    c = out["Close"]
    h = out["High"]
    l = out["Low"]

    out["ema9"] = c.ewm(span=9, adjust=False).mean()
    out["ema21"] = c.ewm(span=21, adjust=False).mean()
    out["ema50"] = c.ewm(span=50, adjust=False).mean()
    out["ema200"] = c.ewm(span=200, adjust=False).mean()

    # True Range & ATR(14)
    prev_c = c.shift(1)
    tr = pd.concat(
        [(h - l), (h - prev_c).abs(), (l - prev_c).abs()], axis=1
    ).max(axis=1)
    out["atr14"] = tr.ewm(alpha=1 / 14, adjust=False).mean()
    out["atr50"] = tr.ewm(alpha=1 / 50, adjust=False).mean()
    out["atr_ratio"] = out["atr14"] / out["atr50"].replace(0, np.nan)
    out["bar_range_atr"] = (h - l) / out["atr14"].replace(0, np.nan)

    # RSI(14) Wilder
    delta = c.diff()
    gain = delta.clip(lower=0).ewm(alpha=1 / 14, adjust=False).mean()
    loss = (-delta.clip(upper=0)).ewm(alpha=1 / 14, adjust=False).mean()
    rs = gain / loss.replace(0, np.nan)
    out["rsi14"] = 100 - (100 / (1 + rs))

    # ADX(14) Wilder
    up_move = h.diff()
    down_move = -l.diff()
    plus_dm = np.where((up_move > down_move) & (up_move > 0), up_move, 0.0)
    minus_dm = np.where((down_move > up_move) & (down_move > 0), down_move, 0.0)
    plus_di = 100 * pd.Series(plus_dm, index=out.index).ewm(alpha=1 / 14, adjust=False).mean() / out["atr14"]
    minus_di = 100 * pd.Series(minus_dm, index=out.index).ewm(alpha=1 / 14, adjust=False).mean() / out["atr14"]
    dx = (100 * (plus_di - minus_di).abs() / (plus_di + minus_di).replace(0, np.nan))
    out["plus_di"] = plus_di
    out["minus_di"] = minus_di
    out["adx14"] = dx.ewm(alpha=1 / 14, adjust=False).mean()

    # Bollinger Z-score & bandwidth (20)
    sma20 = c.rolling(20).mean()
    std20 = c.rolling(20).std()
    out["zscore20"] = (c - sma20) / std20.replace(0, np.nan)
    out["bb_width_atr"] = (4 * std20) / out["atr14"].replace(0, np.nan)

    # Efficiency ratio (Kaufman ER over 20 bars: 0=chop, 1=clean trend)
    net_move = (c - c.shift(20)).abs()
    sum_moves = c.diff().abs().rolling(20).sum()
    out["er20"] = net_move / sum_moves.replace(0, np.nan)

    # Donchian 20 high/low shifted (prior 20 bars)
    out["donch_hi20"] = h.shift(1).rolling(20).max()
    out["donch_lo20"] = l.shift(1).rolling(20).min()

    return out


def analyze_10yr_evolution(df_d1: pd.DataFrame, name: str) -> None:
    """Summarize yearly structural stats and regime clusters over 10 years."""
    if df_d1.empty:
        print(f"\n=== {name} 10-YEAR ANNUAL PROFILE: NO DATA ===")
        return
    d = add_indicators(df_d1).dropna().copy()
    if len(d) < 100:
        print(f"\n=== {name} 10-YEAR ANNUAL PROFILE: INSUFFICIENT DATA ({len(d)}) ===")
        return
    d["year"] = d.index.year
    print(f"\n=== {name} 10-YEAR ANNUAL PROFILE (D1) ===")
    summary = d.groupby("year").agg(
        bars=("Close", "count"),
        close_avg=("Close", "mean"),
        atr14_avg=("atr14", "mean"),
        adx14_avg=("adx14", "mean"),
        er20_avg=("er20", "mean"),
        shock_days=("bar_range_atr", lambda s: int((s > 2.2).sum())),
    )
    print(summary.round(3).to_string())

    # Chronological cluster discovery on training split (first 7 years)
    feat_cols = ["adx14", "er20", "atr_ratio", "bb_width_atr"]
    train = d[d["year"] <= 2023][feat_cols]
    scaler = StandardScaler()
    X_train = scaler.fit_transform(train)
    best_k, best_score = 3, -1.0
    for k in (2, 3, 4):
        km = KMeans(n_clusters=k, n_init=20, random_state=42)
        labels = km.fit_predict(X_train)
        sc = silhouette_score(X_train, labels)
        if sc > best_score:
            best_k, best_score = k, sc
    km = KMeans(n_clusters=best_k, n_init=20, random_state=42).fit(X_train)
    d["cluster"] = km.predict(scaler.transform(d[feat_cols]))
    print(f"\n[{name}] KMeans k={best_k} (train silhouette={best_score:.3f}) cluster centers:")
    print(d.groupby("cluster")[feat_cols + ["bar_range_atr"]].mean().round(3).to_string())


@dataclass
class SimParams:
    name: str
    mode: str  # "baseline" or "adaptive"
    adx_trend_min: float = 22.0
    er_trend_min: float = 0.25
    adx_range_max: float = 20.0
    sl_atr_trend: float = 1.5
    tp_atr_trend: float = 2.6
    sl_atr_range: float = 1.3
    tp_atr_range: float = 2.0
    sl_atr_brk: float = 1.6
    tp_atr_brk: float = 3.0
    be_trigger_r: float = 0.9
    shock_mult: float = 2.5
    spread_cost: float = 0.25  # XAUUSD ~0.25 USD, USDJPY ~0.015 JPY


def backtest_df(df: pd.DataFrame, params: SimParams, allow_sessions: bool = False) -> dict[str, float]:
    """Bar-by-bar realistic simulation with intrabar SL/TP conservative check & breakeven."""
    d = add_indicators(df).dropna().copy()
    if len(d) < 100:
        return {"trades": 0, "win_rate": 0.0, "pf": 0.0, "exp_r": 0.0, "max_dd_r": 0.0}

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
    plus_di = d["plus_di"].to_numpy()
    minus_di = d["minus_di"].to_numpy()
    er = d["er20"].to_numpy()
    z = d["zscore20"].to_numpy()
    dhi = d["donch_hi20"].to_numpy()
    dlo = d["donch_lo20"].to_numpy()
    hours = d.index.hour.to_numpy()

    in_pos = 0  # 1=buy, -1=sell
    entry = sl = tp = init_risk = 0.0
    be_moved = False
    bars_held = 0
    results_r: list[float] = []

    for i in range(5, len(d) - 1):
        # 1. Manage open position on bar i
        if in_pos != 0:
            bars_held += 1
            if in_pos == 1:
                # Conservative: SL check before TP check if same bar hits both
                if lows[i] <= sl:
                    pnl_r = (sl - entry - params.spread_cost) / init_risk
                    results_r.append(pnl_r)
                    in_pos = 0
                    continue
                if highs[i] >= tp:
                    pnl_r = (tp - entry - params.spread_cost) / init_risk
                    results_r.append(pnl_r)
                    in_pos = 0
                    continue
                if not be_moved and (highs[i] - entry) >= params.be_trigger_r * init_risk:
                    sl = entry + params.spread_cost * 1.2
                    be_moved = True
                if bars_held >= 48:
                    pnl_r = (closes[i] - entry - params.spread_cost) / init_risk
                    results_r.append(pnl_r)
                    in_pos = 0
                    continue
            else:
                if highs[i] >= sl:
                    pnl_r = (entry - sl - params.spread_cost) / init_risk
                    results_r.append(pnl_r)
                    in_pos = 0
                    continue
                if lows[i] <= tp:
                    pnl_r = (entry - tp - params.spread_cost) / init_risk
                    results_r.append(pnl_r)
                    in_pos = 0
                    continue
                if not be_moved and (entry - lows[i]) >= params.be_trigger_r * init_risk:
                    sl = entry - params.spread_cost * 1.2
                    be_moved = True
                if bars_held >= 48:
                    pnl_r = (entry - closes[i] - params.spread_cost) / init_risk
                    results_r.append(pnl_r)
                    in_pos = 0
                    continue

        # 2. Entry signal on closed bar i-1, filled at open[i]
        if in_pos != 0:
            continue

        if allow_sessions:
            hr = hours[i]
            # Rollover protection 21-22 UTC
            if hr == 22:
                continue

        cur_atr = atr[i - 1]
        if cur_atr <= 0:
            continue
        if (highs[i - 1] - lows[i - 1]) > cur_atr * params.shock_mult:
            continue

        sig = 0
        sl_mult = params.sl_atr_trend
        tp_mult = params.tp_atr_trend

        if params.mode == "baseline":
            # Original static scalper logic
            if adx[i - 1] >= 22.0:
                pb_bull = min(rsi[i - 2], rsi[i - 3], rsi[i - 4]) <= 48.0
                if (
                    closes[i - 1] > ema200[i - 1]
                    and ema9[i - 1] >= ema21[i - 1]
                    and pb_bull
                    and rsi[i - 2] <= 55.0
                    and rsi[i - 1] > 55.0
                    and closes[i - 1] > opens[i - 1]
                    and closes[i - 1] > ema9[i - 1]
                ):
                    sig = 1
                pb_bear = max(rsi[i - 2], rsi[i - 3], rsi[i - 4]) >= 52.0
                if (
                    closes[i - 1] < ema200[i - 1]
                    and ema9[i - 1] <= ema21[i - 1]
                    and pb_bear
                    and rsi[i - 2] >= 45.0
                    and rsi[i - 1] < 45.0
                    and closes[i - 1] < opens[i - 1]
                    and closes[i - 1] < ema9[i - 1]
                ):
                    sig = -1
        else:
            # Adaptive Multi-Regime Playbook
            is_trend = adx[i - 1] >= params.adx_trend_min and er[i - 1] >= params.er_trend_min
            is_range = adx[i - 1] < params.adx_range_max and atr_ratio[i - 1] < 1.15
            is_squeeze_brk = atr_ratio[i - 1] >= 1.15 and adx[i - 1] > adx[i - 2]

            if is_trend:
                # 1. Trend Pullback (with DI confirmation & relaxed pullback threshold)
                pb_bull = min(rsi[i - 2], rsi[i - 3], rsi[i - 4]) <= 50.0
                if (
                    closes[i - 1] > ema50[i - 1]
                    and ema21[i - 1] > ema200[i - 1]
                    and ema9[i - 1] > ema21[i - 1]
                    and plus_di[i - 1] > minus_di[i - 1]
                    and pb_bull
                    and rsi[i - 2] <= 54.0
                    and rsi[i - 1] > 54.0
                    and closes[i - 1] > opens[i - 1]
                ):
                    sig = 1
                    sl_mult, tp_mult = params.sl_atr_trend, params.tp_atr_trend

                pb_bear = max(rsi[i - 2], rsi[i - 3], rsi[i - 4]) >= 50.0
                if (
                    sig == 0
                    and closes[i - 1] < ema50[i - 1]
                    and ema21[i - 1] < ema200[i - 1]
                    and ema9[i - 1] < ema21[i - 1]
                    and minus_di[i - 1] > plus_di[i - 1]
                    and pb_bear
                    and rsi[i - 2] >= 46.0
                    and rsi[i - 1] < 46.0
                    and closes[i - 1] < opens[i - 1]
                ):
                    sig = -1
                    sl_mult, tp_mult = params.sl_atr_trend, params.tp_atr_trend

            elif is_range:
                # 2. Range Mean-Reversion (Only fade into macro bias or neutral)
                if (
                    z[i - 2] <= -1.6
                    and z[i - 1] > -1.4
                    and rsi[i - 1] < 45.0
                    and closes[i - 1] > opens[i - 1]
                    and closes[i - 1] >= ema200[i - 1] - 1.5 * cur_atr
                ):
                    sig = 1
                    sl_mult, tp_mult = params.sl_atr_range, params.tp_atr_range
                elif (
                    z[i - 2] >= 1.6
                    and z[i - 1] < 1.4
                    and rsi[i - 1] > 55.0
                    and closes[i - 1] < opens[i - 1]
                    and closes[i - 1] <= ema200[i - 1] + 1.5 * cur_atr
                ):
                    sig = -1
                    sl_mult, tp_mult = params.sl_atr_range, params.tp_atr_range

            if sig == 0 and is_squeeze_brk:
                # 3. Volatility Expansion Breakout aligned with 200 EMA
                if closes[i - 1] > dhi[i - 1] and closes[i - 1] > ema200[i - 1] and plus_di[i - 1] > minus_di[i - 1]:
                    sig = 1
                    sl_mult, tp_mult = params.sl_atr_brk, params.tp_atr_brk
                elif closes[i - 1] < dlo[i - 1] and closes[i - 1] < ema200[i - 1] and minus_di[i - 1] > plus_di[i - 1]:
                    sig = -1
                    sl_mult, tp_mult = params.sl_atr_brk, params.tp_atr_brk

        if sig != 0:
            in_pos = sig
            entry = opens[i]
            init_risk = cur_atr * sl_mult
            reward = cur_atr * tp_mult
            sl = entry - sig * init_risk
            tp = entry + sig * reward
            be_moved = False
            bars_held = 0

    n = len(results_r)
    if n == 0:
        return {"trades": 0, "win_rate": 0.0, "pf": 0.0, "exp_r": 0.0, "max_dd_r": 0.0}
    arr = np.array(results_r)
    wins = arr[arr > 0]
    losses = arr[arr <= 0]
    gross_win = wins.sum() if len(wins) else 0.0
    gross_loss = abs(losses.sum()) if len(losses) else 1e-9
    eq = np.cumsum(arr)
    peak = np.maximum.accumulate(np.insert(eq, 0, 0.0))[1:]
    max_dd = np.max(peak - eq) if len(eq) else 0.0
    return {
        "trades": n,
        "win_rate": float((arr > 0).mean() * 100),
        "pf": float(gross_win / gross_loss),
        "exp_r": float(arr.mean()),
        "total_r": float(arr.sum()),
        "max_dd_r": float(max_dd),
    }


def main() -> None:
    xau = fetch_symbol_data("GC=F", "XAUUSD")
    usdjpy = fetch_symbol_data("USDJPY=X", "USDJPY")

    analyze_10yr_evolution(xau["D1"], "XAUUSD")
    analyze_10yr_evolution(usdjpy["D1"], "USDJPY")

    for name, frames, spread in [("XAUUSD", xau, 0.25), ("USDJPY", usdjpy, 0.015)]:
        print(f"\n================ WALK-FORWARD COMPARISON: {name} ================")
        for tf, use_sess in [("D1", False), ("H1", True), ("M15", True), ("M5", True)]:
            df = frames[tf]
            if df.empty:
                print(f"[{tf}] SKIPPED (no data)")
                continue
            base = backtest_df(df, SimParams(f"{name}_base", "baseline", spread_cost=spread), use_sess)
            adap = backtest_df(df, SimParams(f"{name}_adap", "adaptive", spread_cost=spread), use_sess)
            print(f"[{tf}] BASELINE -> {base}")
            print(f"[{tf}] ADAPTIVE -> {adap}")

        # Out-of-sample split on H1 (Year 1 vs Year 2) and D1 (2016-2020 vs 2021-2026)
        d1 = frames["D1"]
        if not d1.empty:
            for label, sub in [("D1 2016-2020", d1[d1.index.year <= 2020]), ("D1 2021-2026", d1[d1.index.year >= 2021])]:
                res = backtest_df(sub, SimParams(label, "adaptive", spread_cost=spread), False)
                print(f"[{label}] ADAPTIVE -> {res}")


if __name__ == "__main__":
    main()
