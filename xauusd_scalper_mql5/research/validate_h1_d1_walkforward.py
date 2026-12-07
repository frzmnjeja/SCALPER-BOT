"""Walk-forward validation on 10y D1, 2.5y H1 (with H4 HTF), and 60d M5/M15 (with H1 HTF)."""

from __future__ import annotations

from pathlib import Path
import numpy as np
import pandas as pd

from analyze_10yr_regimes import add_indicators
from optimize_regime_rules import load_tf, merge_htf, simulate_playbook

DATA_DIR = Path(__file__).parent / "data"


def resample_ohlcv(df: pd.DataFrame, rule: str) -> pd.DataFrame:
    agg = {"Open": "first", "High": "max", "Low": "min", "Close": "last"}
    if "Volume" in df.columns:
        agg["Volume"] = "sum"
    return df.resample(rule).agg(agg).dropna(subset=["Open", "High", "Low", "Close"])


def eval_split_h1(sym: str, spread: float) -> None:
    h1 = load_tf(sym, "H1")
    h4 = resample_ohlcv(h1, "4h")
    merged = merge_htf(h1, h4)

    # Walk-forward split: In-sample (2024 - 2025.06) vs Out-of-Sample (2025.07 - 2026.11)
    split_date = pd.Timestamp("2025-07-01", tz="UTC")
    is_df = merged[merged.index < split_date]
    oos_df = merged[merged.index >= split_date]

    print(f"\n=== {sym} H1 WALK-FORWARD (IS n={len(is_df):,}, OOS n={len(oos_df):,}) ===")
    for label, sub in [("IN-SAMPLE (2024-2025H1)", is_df), ("OUT-OF-SAMPLE (2025H2-2026)", oos_df)]:
        for pb in ["trend", "range", "breakout", "combined"]:
            res = simulate_playbook(
                sub, pb, spread,
                sl_atr=1.5, tp_atr=2.4, be_r=0.8,
                min_atr_spread_mult=4.5, session_filter=True,
            )
            print(f"  {label:28s} | {pb:8s} -> {res}")


def eval_ltf_tuned(sym: str, spread: float) -> None:
    h1 = load_tf(sym, "H1")
    for tf in ["M15", "M5"]:
        ltf = load_tf(sym, tf)
        merged = merge_htf(ltf, h1)
        mid = merged.index[len(merged) // 2]
        print(f"\n=== {sym} {tf} SPLIT HALF-1 vs HALF-2 (spread={spread}) ===")
        for label, sub in [("H1-FIRST-MONTH", merged[merged.index < mid]), ("H2-SECOND-MONTH", merged[merged.index >= mid])]:
            res = simulate_playbook(
                sub, "combined", spread,
                sl_atr=1.5, tp_atr=2.4, be_r=0.8,
                min_atr_spread_mult=4.5, session_filter=True,
            )
            print(f"  {label:16s} | combined -> {res}")


def main() -> None:
    for sym, sp in [("XAUUSD", 0.25), ("USDJPY", 0.015)]:
        eval_split_h1(sym, sp)
        eval_ltf_tuned(sym, sp)


if __name__ == "__main__":
    main()
