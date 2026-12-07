//+------------------------------------------------------------------+
//|                                       DualPair_Test_Harness.mq5  |
//|                    Copyright 2026, Antigravity Adaptive Trading  |
//+------------------------------------------------------------------+
#property script_show_inputs

input string InpPair1 = "XAUUSD";
input string InpPair2 = "USDJPY";

bool CheckPair(const string base)
{
   string acctCurr = AccountInfoString(ACCOUNT_CURRENCY);
   bool isCent = (StringFind(acctCurr, "USC") >= 0);
   string cands[4];
   if(isCent) { cands[0] = base + "c"; cands[1] = base + "m"; cands[2] = base; cands[3] = base + ".r"; }
   else       { cands[0] = base + "m"; cands[1] = base; cands[2] = base + "c"; cands[3] = base + ".r"; }

   string found = "";
   for(int i = 0; i < 4; i++)
   {
      if(SymbolSelect(cands[i], true) && SymbolInfoInteger(cands[i], SYMBOL_TRADE_MODE) == SYMBOL_TRADE_MODE_FULL)
      {
         found = cands[i];
         break;
      }
   }
   if(found == "") { PrintFormat("[FAIL] %s not tradable.", base); return false; }

   MqlTick tk; SymbolInfoTick(found, tk);
   double pt = SymbolInfoDouble(found, SYMBOL_POINT);
   int dig = (int)SymbolInfoInteger(found, SYMBOL_DIGITS);
   double pipPt = (dig == 3 || dig == 5) ? pt * 10.0 : pt;
   double tv = SymbolInfoDouble(found, SYMBOL_TRADE_TICK_VALUE);
   double ts = SymbolInfoDouble(found, SYMBOL_TRADE_TICK_SIZE);
   double atrBuf[1];
   int hATR = iATR(found, PERIOD_M5, 14);
   Sleep(250);
   bool okATR = (hATR != INVALID_HANDLE && CopyBuffer(hATR, 0, 1, 1, atrBuf) == 1);
   if(hATR != INVALID_HANDLE) IndicatorRelease(hATR);

   PrintFormat("[PASS] %s resolved=%s | Digits=%d | Spread=%.1f pts | TickVal=%.4f | M5 ATR=%.4f (%s)",
               base, found, dig, (tk.ask - tk.bid) / pipPt, tv / MathMax(ts, 1e-9) * pt,
               (okATR ? atrBuf[0] : 0.0), (okATR ? "OK" : "SYNCING"));
   return true;
}

void OnStart()
{
   Print("=== DUAL-PAIR ADAPTIVE PRO DIAGNOSTICS ===");
   PrintFormat("Account #%I64d | Currency=%s | Equity=%.2f | AlgoAllowed=%d",
               AccountInfoInteger(ACCOUNT_LOGIN),
               AccountInfoString(ACCOUNT_CURRENCY),
               AccountInfoDouble(ACCOUNT_EQUITY),
               (int)TerminalInfoInteger(TERMINAL_TRADE_ALLOWED));
   CheckPair(InpPair1);
   CheckPair(InpPair2);
   MqlCalendarValue usVals[], jpVals[];
   int usC = CalendarValueHistory(usVals, TimeCurrent() - 86400, TimeCurrent() + 86400, "US");
   int jpC = CalendarValueHistory(jpVals, TimeCurrent() - 86400, TimeCurrent() + 86400, "JP");
   PrintFormat("Calendar US=%d events | JP=%d events (48h window)", usC, jpC);
}
//+------------------------------------------------------------------+
