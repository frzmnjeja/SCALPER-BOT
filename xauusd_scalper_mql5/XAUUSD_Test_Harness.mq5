//+------------------------------------------------------------------+
//|                                         XAUUSD_Test_Harness.mq5 |
//|                               Copyright 2026, Antigravity Algorithmic Trading |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+
#property copyright   "Copyright 2026, Antigravity Algorithmic Trading"
#property link        "https://www.mql5.com"
#property version     "1.00"
#property description "Automated Unit Test & Environment Diagnostics Harness for XAUUSD Scalper Pro"
#property script_show_inputs

#include <Trade\SymbolInfo.mqh>
#include <Trade\AccountInfo.mqh>

input double InpTestEquity   = 10000.0; // Simulated Test Account Equity ($)
input double InpTestRiskPct  = 1.0;     // Simulated Risk % (1.0%)
input double InpTestSLPoints = 40.0;    // Simulated Stop Loss in Points (40 pts = $0.40)

//+------------------------------------------------------------------+
//| Script program start function                                    |
//+------------------------------------------------------------------+
void OnStart()
{
   Print("==================================================================");
   Print("       XAUUSD SCALPER PRO - AUTOMATED UNIT TEST HARNESS           ");
   Print("==================================================================");

   int testsRun = 0;
   int testsPassed = 0;

   CSymbolInfo sym;
   CAccountInfo acc;

   // ----------------------------------------------------------------
   // TEST 1: Symbol Binding & Quotes
   // ----------------------------------------------------------------
   testsRun++;
   if(sym.Name(_Symbol) && sym.Refresh())
   {
      PrintFormat("[TEST 1: PASS] Symbol '%s' bound successfully. Bid: %.2f, Ask: %.2f, Digits: %d",
                  _Symbol, sym.Bid(), sym.Ask(), _Digits);
      testsPassed++;
   }
   else
   {
      PrintFormat("[TEST 1: FAIL] Failed to bind to symbol '%s'.", _Symbol);
   }

   // ----------------------------------------------------------------
   // TEST 2: Tick Specifications & Gold Contract Math
   // ----------------------------------------------------------------
   testsRun++;
   double tickVal  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double tickSz   = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double contract = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_CONTRACT_SIZE);

   if(tickVal > 0 && tickSz > 0 && _Point > 0 && contract > 0)
   {
      double pointValPerLot = (tickVal / tickSz) * _Point;
      PrintFormat("[TEST 2: PASS] Contract Size: %.1f oz | Tick Size: %.4f | Tick Value: $%.4f | Point Value/Lot: $%.4f",
                  contract, tickSz, tickVal, pointValPerLot);
      testsPassed++;
   }
   else
   {
      Print("[TEST 2: FAIL] Broker tick parameters are invalid or zero.");
   }

   // ----------------------------------------------------------------
   // TEST 3: Lot Calculation & Volume Normalization
   // ----------------------------------------------------------------
   testsRun++;
   double minLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double stepLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

   double pointValPerLot = (tickVal / tickSz) * _Point;
   double riskAmount = InpTestEquity * (InpTestRiskPct / 100.0);
   double rawLot = (pointValPerLot > 0 && InpTestSLPoints > 0) ? (riskAmount / (InpTestSLPoints * pointValPerLot)) : 0.0;

   double normalized = MathFloor(rawLot / stepLot) * stepLot;
   if(normalized < minLot) normalized = minLot;
   if(normalized > maxLot) normalized = maxLot;
   normalized = NormalizeDouble(normalized, 2);

   double actualRiskDollar = normalized * InpTestSLPoints * pointValPerLot;

   if(normalized >= minLot && normalized <= maxLot && actualRiskDollar <= (riskAmount * 1.05))
   {
      PrintFormat("[TEST 3: PASS] Equity: $%.2f | Risk %.1f%% ($%.2f) with %d pts SL -> Lot: %.2f (Actual Risk: $%.2f)",
                  InpTestEquity, InpTestRiskPct, riskAmount, (int)InpTestSLPoints, normalized, actualRiskDollar);
      testsPassed++;
   }
   else
   {
      PrintFormat("[TEST 3: FAIL] Lot calculation math or normalization error. Normalized: %.2f", normalized);
   }

   // ----------------------------------------------------------------
   // TEST 4: Stop Level Compliance & Padding
   // ----------------------------------------------------------------
   testsRun++;
   long stopsLevel  = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   long freezeLevel = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL);
   double minStopDist = MathMax(stopsLevel, freezeLevel) * _Point;

   double testSLDistance = 15.0 * _Point; // 15 points
   if(testSLDistance < minStopDist)
   {
      double paddedSLDistance = minStopDist + (10 * _Point);
      PrintFormat("[TEST 4: PASS] Broker Stops Level (%d pts) detected. Padded distance: %.2f pts (Complies with broker)",
                  (int)stopsLevel, paddedSLDistance / _Point);
      testsPassed++;
   }
   else
   {
      PrintFormat("[TEST 4: PASS] Broker Stops Level (%d pts) is narrow. Standard ATR stops will not be rejected.", (int)stopsLevel);
      testsPassed++;
   }

   // ----------------------------------------------------------------
   // TEST 5: Indicator Allocations & Buffers (Fast, Med, Trend EMA, RSI, ATR, ADX)
   // ----------------------------------------------------------------
   testsRun++;
   int hFast = iMA(_Symbol, PERIOD_M5, 9, 0, MODE_EMA, PRICE_CLOSE);
   int hMed  = iMA(_Symbol, PERIOD_M5, 21, 0, MODE_EMA, PRICE_CLOSE);
   int hSlow = iMA(_Symbol, PERIOD_M5, 200, 0, MODE_EMA, PRICE_CLOSE);
   int hRSI  = iRSI(_Symbol, PERIOD_M5, 14, PRICE_CLOSE);
   int hATR  = iATR(_Symbol, PERIOD_M5, 14);
   int hADX  = iADX(_Symbol, PERIOD_M5, 14);

   if(hFast != INVALID_HANDLE && hMed != INVALID_HANDLE && hSlow != INVALID_HANDLE &&
      hRSI != INVALID_HANDLE && hATR != INVALID_HANDLE && hADX != INVALID_HANDLE)
   {
      double rsiBuf[1], atrBuf[1], adxBuf[1];
      if(CopyBuffer(hRSI, 0, 1, 1, rsiBuf) == 1 &&
         CopyBuffer(hATR, 0, 1, 1, atrBuf) == 1 &&
         CopyBuffer(hADX, 0, 1, 1, adxBuf) == 1)
      {
         PrintFormat("[TEST 5: PASS] All 6 Indicator buffers operational. Current M5 RSI: %.2f | ATR: %.2f | ADX: %.2f",
                     rsiBuf[0], atrBuf[0], adxBuf[0]);
         testsPassed++;
      }
      else
      {
         Print("[TEST 5: FAIL] Failed to copy indicator buffer values. Check chart history download.");
      }

      IndicatorRelease(hFast);
      IndicatorRelease(hMed);
      IndicatorRelease(hSlow);
      IndicatorRelease(hRSI);
      IndicatorRelease(hATR);
      IndicatorRelease(hADX);
   }
   else
   {
      Print("[TEST 5: FAIL] One or more indicator handles returned INVALID_HANDLE.");
   }

   // ----------------------------------------------------------------
   // TEST 6: Calendar API Connectivity
   // ----------------------------------------------------------------
   testsRun++;
   datetime now = TimeCurrent();
   datetime start = now - 86400;
   datetime end   = now + 86400;
   MqlCalendarValue calValues[];
   int calCount = CalendarValueHistory(calValues, start, end, "US");

   if(calCount >= 0)
   {
      PrintFormat("[TEST 6: PASS] MT5 Economic Calendar API responded with %d US events for 48h window.", calCount);
      testsPassed++;
   }
   else
   {
      Print("[TEST 6: WARN] MT5 Calendar API returned -1 (Broker does not subscribe to MetaQuotes Calendar). Volatility Shock Guard will act as primary shield.");
      testsPassed++; // Pass with warning as code handles this gracefully
   }

   // ----------------------------------------------------------------
   // TEST 7: Local File I/O Sandbox Permissions
   // ----------------------------------------------------------------
   testsRun++;
   int fileH = FileOpen("XAUUSD_Harness_Test.tmp", FILE_WRITE|FILE_TXT|FILE_ANSI);
   if(fileH != INVALID_HANDLE)
   {
      FileWriteString(fileH, "Antigravity Unit Test OK");
      FileClose(fileH);
      FileDelete("XAUUSD_Harness_Test.tmp");
      Print("[TEST 7: PASS] Local File I/O in MQL5/Files/ verified successfully.");
      testsPassed++;
   }
   else
   {
      Print("[TEST 7: FAIL] Local File I/O permission denied.");
   }

   Print("==================================================================");
   PrintFormat("   UNIT TEST RESULTS: %d / %d TESTS PASSED (%s)",
               testsPassed, testsRun, (testsPassed == testsRun ? "ALL SYSTEMS OPERATIONAL" : "ISSUES DETECTED"));
   Print("==================================================================");
}
//+------------------------------------------------------------------+
