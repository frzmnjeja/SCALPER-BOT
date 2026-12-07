"""Live Monday Dec 7 market & regime analysis for XAUUSD and USDJPY."""

from __future__ import annotations

import pandas as pd
import numpy as np
import yfinance as yf

from analyze_10yr_regimes import add_indicators


def analyze_live(ticker: str, label: str, sl_m: float, tp_m: float) -> None:
    print(f"\n================ LIVE ANALYSIS: {label} ({ticker}) ================")
    for tf, period, interval in [("H1", "30d", "1h"), ("M5", "5d", "5m")]:
        df = yf.Ticker(ticker).history(period=period, interval=interval, auto_adjust=False)
        if df is None or df.empty:
            print(f"[{tf}] No live data returned.")
            continue
        df = df[["Open", "High", "Low", "Close", "Volume"]].dropna(subset=["Open", "High", "Low", "Close"])
        df = df[df["High"] > df["Low"]].copy()
        df.index = pd.to_datetime(df.index, utc=True)
        ind = add_indicators(df).dropna()
        if ind.empty:
            print(f"[{tf}] Insufficient bars for indicators ({len(df)}).")
            continue

        last = ind.iloc[-1]
        prev = ind.iloc[-2]
        ts = ind.index[-1]
        trend = "BULLISH" if (last["Close"] > last["ema50"] and last["ema50"] > last["ema200"] and last["plus_di"] > last["minus_di"]) else (
                "BEARISH" if (last["Close"] < last["ema50"] and last["ema50"] < last["ema200"] and last["minus_di"] > last["plus_di"]) else "MIXED / TRANSITION"
        )
        print(f"[{tf} @ {ts.strftime('%Y-%m-%d %H:%M UTC')}] Close={last['Close']:.3f} | Bias={trend}")
        print(f"  EMA9={last['ema9']:.3f} | EMA21={last['ema21']:.3f} | EMA50={last['ema50']:.3f} | EMA200={last['ema200']:.3f}")
        print(f"  ADX14={last['adx14']:.1f} (+DI={last['plus_di']:.1f}, -DI={last['minus_di']:.1f}) | ER20={last['er20']:.3f} | RSI14={last['rsi14']:.1f}")
        print(f"  ATR14={last['atr14']:.4f} | ATR_Ratio={last['atr_ratio']:.2f} | Donch20=[{last['donch_lo20']:.3f}, {last['donch_hi20']:.3f}]")
        if tf == "M5":
            sl_d = last["atr14"] * sl_m
            tp_d = last["atr14"] * tp_m
            print(f"  Planned Stops: SL={sl_d:.4f} | TP={tp_d:.4f} (R:R 1:{tp_m/sl_m:.2f})")
            print(f"  Last 4h High/Low: {df['High'].iloc[-48:].max():.3f} / {df['Low'].iloc[-48:].min():.3f}")
            print(f"  Shock Check: prev_range/ATR={prev['bar_range_atr']:.2f}")


def main() -> None:
    analyze_live("GC=F", "XAUUSD (COMEX Gold Proxy)", 1.6, 2.7)
    analyze_live("USDJPY=X", "USDJPY Spot", 1.8, 2.8)


if __name__ == "__main__":
    main()
