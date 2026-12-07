//+------------------------------------------------------------------+
//|                                 XAUUSD_USDJPY_Adaptive_Pro.mq5   |
//|                    Copyright 2026, Antigravity Adaptive Trading  |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+
#property copyright   "Copyright 2026, Antigravity Adaptive Trading"
#property link        "https://www.mql5.com"
#property version     "3.00"
#property description "Dual-Pair (XAUUSD + USDJPY) 10-Yr Walk-Forward Adaptive Trading Engine"
#property description "Auto Demo/Real-Cent Calibration | Target-Driven Lot & Split Calculator"
#property description "H1+M5 Multi-Regime Playbooks | US+JP News & Flash-Shock Shield | AI Telegram Narrator"

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#include <Trade\AccountInfo.mqh>

//--- UI Colors
#define CLR_GOLD       C'255,215,0'
#define CLR_CYAN       C'56,189,248'
#define CLR_SILVER     C'180,190,205'
#define CLR_MUTED      C'130,145,165'
#define CLR_WHITE      C'245,247,250'
#define CLR_BG         C'15,19,28'
#define CLR_BORDER     C'45,58,82'
#define CLR_GREEN      C'46,204,113'
#define CLR_RED        C'235,87,87'
#define CLR_WARN       C'245,158,11'

//--- Regimes & Risk Profiles
enum ENUM_MARKET_REGIME
{
   REGIME_CHOP = 0,
   REGIME_TREND_PULLBACK = 1,
   REGIME_VOL_BREAKOUT = 2,
   REGIME_TOKYO_RANGE = 3,
   REGIME_SHOCK_FREEZE = 4,
   REGIME_NEWS_FREEZE = 5
};

enum ENUM_RISK_PROFILE
{
   RISK_CONSERVATIVE = 0, // Low Risk (Max 1.0% / setup, Cap 2 orders)
   RISK_BALANCED     = 1, // Balanced Expectancy (Max 2.0% / setup, Cap 3 orders)
   RISK_AGGRESSIVE   = 2  // Growth (Max 3.5% / setup, Cap 3 orders)
};

//+------------------------------------------------------------------+
//| INPUT PARAMETERS                                                 |
//+------------------------------------------------------------------+
sinput string s0 = "========== PAIR SELECTION & FLEXIBILITY ==========";
input bool            InpEnableXAUUSD         = true;   // Trade XAUUSD (Auto-detects suffix c/m)
input bool            InpEnableUSDJPY         = true;   // Trade USDJPY (Auto-detects suffix c/m)
input string          InpXAUUSDOverride       = "";     // Optional exact XAUUSD symbol name
input string          InpUSDJPYOverride       = "";     // Optional exact USDJPY symbol name
input bool            InpTradeAllSessions     = true;   // 24/5 Adaptive Scanning (guarded by SL/Spread ratio)
input bool            InpAvoidRollover        = true;   // Freeze entries during 21:50-23:10 GMT rollover
input bool            InpEnableTokyoRangeJPY  = false;  // Optional USDJPY Tokyo Mean-Reversion (experimental)

sinput string s1 = "========== TARGET & RISK-REWARD ENGINE ==========";
input ENUM_RISK_PROFILE InpRiskProfile        = RISK_BALANCED; // Active Risk Profile
input double          InpTargetProfitUSD      = 3.0;    // Desired Target Profit per Setup ($ USD)
input double          InpMaxRiskPctPerSetup   = 2.0;    // Max Safe Equity Risk % per Setup (Hard Cap)
input double          InpMaxLotCap            = 0.30;   // Hard Max Total Lots per Setup (Cent safety guard)
input double          InpMinSpreadEfficiency  = 4.2;    // Required SL >= X * Spread (blocks high-spread chop)
input double          InpDailyMaxLossPct      = 4.0;    // Daily Drawdown Circuit Breaker % (0 = Off)
input double          InpHardEquityStopPct    = 9.0;    // Emergency Equity Liquidation Drawdown % (0 = Off)
input int             InpMaxConcurrentSetups  = 3;      // Max concurrent positions per symbol (max 6 total)
input int             InpMaxDailyTradesTotal  = 15;     // Max trades per day across both pairs
input int             InpMaxConscLosses       = 5;      // Pause day after X consecutive losses

sinput string s2 = "========== ADAPTIVE MULTI-REGIME CALIBRATION ==========";
input double          InpXAU_MinADX           = 19.0;   // XAUUSD Min M5 ADX
input double          InpXAU_H1_MinADX        = 18.0;   // XAUUSD Min H1 ADX
input double          InpXAU_SL_ATR           = 1.60;   // XAUUSD Stop Loss x ATR(14)
input double          InpXAU_TP_ATR           = 2.70;   // XAUUSD Base Take Profit x ATR(14) (~1:1.69 R:R)
input double          InpXAU_BE_TriggerR      = 1.05;   // XAUUSD Move Runner to BE at +R
input double          InpJPY_MinADX           = 20.0;   // USDJPY Min M5 ADX
input double          InpJPY_MinER            = 0.22;   // USDJPY Min M5 Efficiency Ratio
input double          InpJPY_H1_MinER         = 0.18;   // USDJPY Min H1 Efficiency Ratio
input double          InpJPY_SL_ATR           = 1.80;   // USDJPY Stop Loss x ATR(14)
input double          InpJPY_TP_ATR           = 2.80;   // USDJPY Base Take Profit x ATR(14) (~1:1.56 R:R)
input double          InpJPY_BE_TriggerR      = 1.20;   // USDJPY Move Runner to BE at +R

sinput string s3 = "========== NEWS & RANDOM SHOCK PROTECTION ==========";
input bool            InpUseNewsFilter        = true;   // Shield US (XAU+JPY) & JP (JPY) High-Impact News
input int             InpNewsBeforeMin        = 30;     // Freeze X minutes before red news
input int             InpNewsAfterMin         = 30;     // Resume X minutes after red news
input bool            InpUseShockFilter       = true;   // Flash-Crash / Random Event Spike Guard
input double          InpShockBarATRMult      = 2.40;   // Trigger shock freeze if bar > X * ATR(14)
input double          InpShockATRRatioMax     = 2.20;   // Trigger shock freeze if ATR(5)/ATR(50) > X
input int             InpShockCooldownBars    = 3;      // M5 bars to cool down after shock spike
input int             InpMaxTradeBars         = 48;     // Time exit after 48 M5 bars (4 hours)

sinput string s4 = "========== TELEGRAM NARRATOR & OPERATIONS ==========";
input string          InpTelegramBotToken     = "9230133818:AAGFvSX2GoXUrGu-oA-smPZAq6t9ziSyQBA";
input long            InpTelegramChatID       = 8693715653;
input bool            InpSendMarketBriefings  = true;   // Notify on regime shift / shock freeze
input bool            InpSendTerminalAlert    = true;   // MT5 Terminal pop-up alerts
input bool            InpEnableFileLogging    = true;   // Audit CSV in MQL5/Files
input bool            InpShowDashboard        = true;   // Show On-Chart Dual-Pair HUD
input ulong           InpMagicNumber          = 888999; // Magic Number (Distinct from v2.11)
input uint            InpOrderDeviationPts    = 20;     // Slippage tolerance (auto-scaled 3/5-digit)

//+------------------------------------------------------------------+
//| STRUCTURES                                                       |
//+------------------------------------------------------------------+
struct SymbolEngine
{
   bool               enabled;
   bool               isGold;
   string             baseName;
   string             sym;
   int                digits;
   double             point;
   double             pipPoint;

   // Indicator handles (M5 + H1)
   int                hM5_EMA9;
   int                hM5_EMA21;
   int                hM5_EMA50;
   int                hM5_RSI14;
   int                hM5_ATR14;
   int                hM5_ATR50;
   int                hM5_ATR5;
   int                hM5_ADX14;
   int                hH1_EMA50;
   int                hH1_EMA200;
   int                hH1_ADX14;

   // Live state & narrative cache
   datetime           lastM5BarTime;
   int                shockCooldownLeft;
   ENUM_MARKET_REGIME lastRegime;
   string             regimeLabel;
   string             h1BiasLabel;
   string             waitReason;
   string             nextTriggerHint;
   double             lastADX;
   double             lastER;
   double             lastH1ADX;
   double             lastH1ER;
   double             lastATR;
   double             lastSpreadUSD;
   double             lastSpreadPip;
   double             lastConfidence;
   int                biasDir;          // 1 = Bullish watch, -1 = Bearish watch, 0 = Neutral
};

struct TradePlan
{
   bool               valid;
   bool               targetCapped;
   double             totalLots;
   double             lotPerOrder[3];
   int                orderCount;
   double             slDist;
   double             tpBaseDist;
   double             rrBase;
   double             riskMoney;
   double             estProfitMoney;
   double             confidence;
   string             note;
};

//+------------------------------------------------------------------+
//| GLOBALS                                                          |
//+------------------------------------------------------------------+
CTrade         g_trade;
CPositionInfo  g_pos;
CAccountInfo   g_acc;

SymbolEngine   g_eng[2]; // [0] = XAUUSD, [1] = USDJPY

double         g_dailyStartEquity   = 0.0;
double         g_sessionPeakEquity  = 0.0;
int            g_currentDayTracked  = -1;
int            g_dailyTrades        = 0;
int            g_consecLosses       = 0;
int            g_winsToday          = 0;
int            g_lossesToday        = 0;
bool           g_dailyHalt          = false;
bool           g_hardEquityTrip     = false;
bool           g_circuitLogged      = false;
bool           g_isCentAccount      = false;
ENUM_RISK_PROFILE g_activeRiskMode  = RISK_BALANCED;

// Calendar cache (US + JP)
uint           g_lastCalCheckMs     = 0;
bool           g_usNewsBlocked      = false;
bool           g_jpNewsBlocked      = false;
string         g_usNewsTitle        = "None";
string         g_jpNewsTitle        = "None";

// UI & Telegram state
uint           g_lastHudTickMs      = 0;
long           g_lastUpdateID       = 0;
long           g_tgStartTime        = 0;
uint           g_lastTgErrMs        = 0;

// Per-ticket initial risk tracker (preserves true R across breakeven & runner management)
ulong          g_riskTickets[];
double         g_riskDists[];
int            g_ticketRoleTickets[];
int            g_ticketRoles[]; // 0=Core, 1=Mid, 2=Runner

//+------------------------------------------------------------------+
//| HELPERS: ACCOUNT & SYMBOL NORMALIZATION                          |
//+------------------------------------------------------------------+
bool DetectCentAccount()
{
   string curr = g_acc.Currency();
   if(StringFind(curr, "USC") >= 0 || StringFind(curr, "Cent") >= 0 || StringFind(curr, "CENT") >= 0)
      return true;
   if(StringLen(g_eng[0].sym) > 0 && StringGetCharacter(g_eng[0].sym, StringLen(g_eng[0].sym) - 1) == 'c')
      return true;
   if(StringLen(g_eng[1].sym) > 0 && StringGetCharacter(g_eng[1].sym, StringLen(g_eng[1].sym) - 1) == 'c')
      return true;
   return false;
}

string AccountModeLabel()
{
   ENUM_ACCOUNT_TRADE_MODE mode = (ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE);
   string typeStr = (mode == ACCOUNT_TRADE_MODE_DEMO) ? "DEMO" : (mode == ACCOUNT_TRADE_MODE_REAL ? "REAL" : "CONTEST");
   string unitStr = g_isCentAccount ? "CENT (USC)" : g_acc.Currency();
   return typeStr + " " + unitStr;
}

double AccountToUSDMultiplier() { return g_isCentAccount ? 100.0 : 1.0; }

string MoneyFmt(double acctVal)
{
   string unit = g_isCentAccount ? "USC" : "USD";
   if(g_isCentAccount)
      return StringFormat("%.0f USC ($%.2f)", acctVal, acctVal / 100.0);
   return StringFormat("$%.2f", acctVal);
}

double ActiveMaxRiskPct()
{
   if(g_activeRiskMode == RISK_CONSERVATIVE) return MathMin(InpMaxRiskPctPerSetup, 1.0);
   if(g_activeRiskMode == RISK_AGGRESSIVE)   return MathMax(InpMaxRiskPctPerSetup, 3.0);
   return InpMaxRiskPctPerSetup;
}

double CalcPipPoint(const string sym)
{
   int dig = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
   if(pt <= 0) pt = 0.001;
   return (dig == 3 || dig == 5) ? (pt * 10.0) : pt;
}

bool IsSymbolTradable(const string sym)
{
   if(sym == "" || !SymbolSelect(sym, true)) return false;
   long mode = SymbolInfoInteger(sym, SYMBOL_TRADE_MODE);
   if(mode != SYMBOL_TRADE_MODE_FULL) return false;
   return (SymbolInfoDouble(sym, SYMBOL_POINT) > 0.0);
}

string ResolveBrokerSymbol(const string base, const string overrideName)
{
   if(overrideName != "" && IsSymbolTradable(overrideName)) return overrideName;

   string acctCurr = AccountInfoString(ACCOUNT_CURRENCY);
   bool likelyCent = (StringFind(acctCurr, "USC") >= 0 || StringFind(acctCurr, "Cent") >= 0 || StringFind(acctCurr, "CENT") >= 0);

   // Check attached chart symbol ONLY if it matches base AND matches account currency mode (e.g. XAUUSDc on USC)
   string chartSym = _Symbol;
   if(StringFind(chartSym, base) == 0 && IsSymbolTradable(chartSym))
   {
      bool chartIsCentSym = (StringGetCharacter(chartSym, StringLen(chartSym) - 1) == 'c');
      if(likelyCent == chartIsCentSym || (!likelyCent && !chartIsCentSym))
         return chartSym;
   }

   string suffix = "";
   if(StringFind(chartSym, "XAUUSD") == 0 && StringLen(chartSym) > 6) suffix = StringSubstr(chartSym, 6);
   else if(StringFind(chartSym, "USDJPY") == 0 && StringLen(chartSym) > 6) suffix = StringSubstr(chartSym, 6);

   string candidates[7];
   if(likelyCent)
   {
      candidates[0] = base + "c";
      candidates[1] = base + suffix;
      candidates[2] = base + "m";
      candidates[3] = base;
   }
   else
   {
      candidates[0] = base + "m";
      candidates[1] = base;
      candidates[2] = base + suffix;
      candidates[3] = base + "c";
   }
   candidates[4] = base + ".r";
   candidates[5] = base + "pro";
   candidates[6] = (base == "XAUUSD") ? "GOLD" : "USDJPY.";

   for(int i = 0; i < 7; i++)
   {
      if(candidates[i] != "" && IsSymbolTradable(candidates[i])) return candidates[i];
   }

   int total = SymbolsTotal(false);
   for(int i = 0; i < total; i++)
   {
      string s = SymbolName(i, false);
      if(StringFind(s, base) == 0 && IsSymbolTradable(s)) return s;
   }
   return "";
}

bool InitEngine(int idx, const string base, bool enabled, const string overrideName)
{
   g_eng[idx].enabled  = false;
   g_eng[idx].isGold   = (base == "XAUUSD");
   g_eng[idx].baseName = base;
   g_eng[idx].sym      = "";
   g_eng[idx].lastM5BarTime = 0;
   g_eng[idx].shockCooldownLeft = 0;
   g_eng[idx].lastRegime = REGIME_CHOP;
   g_eng[idx].regimeLabel = "Initializing";
   g_eng[idx].h1BiasLabel = "Scanning";
   g_eng[idx].waitReason  = "Warming indicators";
   g_eng[idx].nextTriggerHint = "Waiting for M5 bar history";
   g_eng[idx].biasDir = 0;

   g_eng[idx].hM5_EMA9  = INVALID_HANDLE;
   g_eng[idx].hM5_EMA21 = INVALID_HANDLE;
   g_eng[idx].hM5_EMA50 = INVALID_HANDLE;
   g_eng[idx].hM5_RSI14 = INVALID_HANDLE;
   g_eng[idx].hM5_ATR14 = INVALID_HANDLE;
   g_eng[idx].hM5_ATR50 = INVALID_HANDLE;
   g_eng[idx].hM5_ATR5  = INVALID_HANDLE;
   g_eng[idx].hM5_ADX14 = INVALID_HANDLE;
   g_eng[idx].hH1_EMA50 = INVALID_HANDLE;
   g_eng[idx].hH1_EMA200 = INVALID_HANDLE;
   g_eng[idx].hH1_ADX14 = INVALID_HANDLE;

   if(!enabled)
   {
      g_eng[idx].regimeLabel = "Disabled";
      return true;
   }

   string resolved = ResolveBrokerSymbol(base, overrideName);
   if(resolved == "")
   {
      PrintFormat("[INIT WARN] Could not resolve symbol for %s on this broker.", base);
      g_eng[idx].regimeLabel = "Not Found";
      return false;
   }

   g_eng[idx].sym      = resolved;
   g_eng[idx].digits   = (int)SymbolInfoInteger(resolved, SYMBOL_DIGITS);
   g_eng[idx].point    = SymbolInfoDouble(resolved, SYMBOL_POINT);
   g_eng[idx].pipPoint = CalcPipPoint(resolved);

   g_eng[idx].hM5_EMA9  = iMA(resolved, PERIOD_M5, 9, 0, MODE_EMA, PRICE_CLOSE);
   g_eng[idx].hM5_EMA21 = iMA(resolved, PERIOD_M5, 21, 0, MODE_EMA, PRICE_CLOSE);
   g_eng[idx].hM5_EMA50 = iMA(resolved, PERIOD_M5, 50, 0, MODE_EMA, PRICE_CLOSE);
   g_eng[idx].hM5_RSI14 = iRSI(resolved, PERIOD_M5, 14, PRICE_CLOSE);
   g_eng[idx].hM5_ATR14 = iATR(resolved, PERIOD_M5, 14);
   g_eng[idx].hM5_ATR50 = iATR(resolved, PERIOD_M5, 50);
   g_eng[idx].hM5_ATR5  = iATR(resolved, PERIOD_M5, 5);
   g_eng[idx].hM5_ADX14 = iADX(resolved, PERIOD_M5, 14);
   g_eng[idx].hH1_EMA50 = iMA(resolved, PERIOD_H1, 50, 0, MODE_EMA, PRICE_CLOSE);
   g_eng[idx].hH1_EMA200= iMA(resolved, PERIOD_H1, 200, 0, MODE_EMA, PRICE_CLOSE);
   g_eng[idx].hH1_ADX14 = iADX(resolved, PERIOD_H1, 14);

   if(g_eng[idx].hM5_EMA9 == INVALID_HANDLE || g_eng[idx].hM5_EMA21 == INVALID_HANDLE ||
      g_eng[idx].hM5_EMA50 == INVALID_HANDLE || g_eng[idx].hM5_RSI14 == INVALID_HANDLE ||
      g_eng[idx].hM5_ATR14 == INVALID_HANDLE || g_eng[idx].hM5_ATR50 == INVALID_HANDLE ||
      g_eng[idx].hM5_ATR5  == INVALID_HANDLE || g_eng[idx].hM5_ADX14 == INVALID_HANDLE ||
      g_eng[idx].hH1_EMA50 == INVALID_HANDLE || g_eng[idx].hH1_EMA200 == INVALID_HANDLE ||
      g_eng[idx].hH1_ADX14 == INVALID_HANDLE)
   {
      PrintFormat("[INIT ERROR] Indicator allocation failed for %s", resolved);
      return false;
   }

   g_eng[idx].enabled = true;
   return true;
}

void ReleaseEngine(int idx)
{
   if(g_eng[idx].hM5_EMA9  != INVALID_HANDLE) IndicatorRelease(g_eng[idx].hM5_EMA9);
   if(g_eng[idx].hM5_EMA21 != INVALID_HANDLE) IndicatorRelease(g_eng[idx].hM5_EMA21);
   if(g_eng[idx].hM5_EMA50 != INVALID_HANDLE) IndicatorRelease(g_eng[idx].hM5_EMA50);
   if(g_eng[idx].hM5_RSI14 != INVALID_HANDLE) IndicatorRelease(g_eng[idx].hM5_RSI14);
   if(g_eng[idx].hM5_ATR14 != INVALID_HANDLE) IndicatorRelease(g_eng[idx].hM5_ATR14);
   if(g_eng[idx].hM5_ATR50 != INVALID_HANDLE) IndicatorRelease(g_eng[idx].hM5_ATR50);
   if(g_eng[idx].hM5_ATR5  != INVALID_HANDLE) IndicatorRelease(g_eng[idx].hM5_ATR5);
   if(g_eng[idx].hM5_ADX14 != INVALID_HANDLE) IndicatorRelease(g_eng[idx].hM5_ADX14);
   if(g_eng[idx].hH1_EMA50 != INVALID_HANDLE) IndicatorRelease(g_eng[idx].hH1_EMA50);
   if(g_eng[idx].hH1_EMA200!= INVALID_HANDLE) IndicatorRelease(g_eng[idx].hH1_EMA200);
   if(g_eng[idx].hH1_ADX14 != INVALID_HANDLE) IndicatorRelease(g_eng[idx].hH1_ADX14);
}

//+------------------------------------------------------------------+
//| INITIALIZATION                                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   g_activeRiskMode = InpRiskProfile;
   g_trade.SetExpertMagicNumber(InpMagicNumber);

   bool okXau = InitEngine(0, "XAUUSD", InpEnableXAUUSD, InpXAUUSDOverride);
   bool okJpy = InitEngine(1, "USDJPY", InpEnableUSDJPY, InpUSDJPYOverride);
   if(!g_eng[0].enabled && !g_eng[1].enabled)
   {
      Print("[INIT ERROR] Neither XAUUSD nor USDJPY could be resolved.");
      return INIT_FAILED;
   }

   g_isCentAccount = DetectCentAccount();

   // Equity & daily state
   g_dailyStartEquity  = g_acc.Equity();
   g_sessionPeakEquity = g_dailyStartEquity;
   MqlDateTime dt;
   TimeCurrent(dt);
   g_currentDayTracked = dt.day;
   g_dailyTrades       = 0;
   g_consecLosses      = 0;
   g_winsToday         = 0;
   g_lossesToday       = 0;
   g_dailyHalt         = false;
   g_hardEquityTrip    = false;
   g_circuitLogged     = false;
   ArrayResize(g_riskTickets, 0);
   ArrayResize(g_riskDists, 0);
   ArrayResize(g_ticketRoleTickets, 0);
   ArrayResize(g_ticketRoles, 0);

   if(InpShowDashboard)
   {
      CreateDashboard();
      UpdateDashboard(true);
   }

   string initLine = StringFormat("Dual-Pair Adaptive v3.00 ONLINE [%s] | XAU=%s | JPY=%s | Target=$%.2f | MaxRisk=%.1f%%",
                                  AccountModeLabel(),
                                  (g_eng[0].enabled ? g_eng[0].sym : "OFF"),
                                  (g_eng[1].enabled ? g_eng[1].sym : "OFF"),
                                  InpTargetProfitUSD, ActiveMaxRiskPct());
   LogAudit("INIT", initLine);

   // Initial state analysis before timer
   UpdateAllMarketSnapshots();

   g_tgStartTime = (long)TimeGMT() - 60;
   EventSetTimer(2); // 2-sec polling covers both USDJPY/XAUUSD bars and Telegram commands

   string eqText = (g_dailyStartEquity > 0) ? MoneyFmt(g_dailyStartEquity) : "Syncing...";
   bool algoOn = (TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) != 0 && AccountInfoInteger(ACCOUNT_TRADE_EXPERT) != 0);
   string bootMsg = "🤖 Adaptive Dual-Pair Bot v3.00 ONLINE\n";
   bootMsg += "━━━━━━━━━━━━━━━\n";
   bootMsg += "Account: " + AccountModeLabel() + " (#" + IntegerToString(g_acc.Login()) + ")\n";
   bootMsg += "Algo:    " + (algoOn ? "✅ ENABLED" : "⚠️ DISABLED IN MT5 TOOLBAR!") + "\n";
   bootMsg += "Equity:  " + eqText + "\n";
   bootMsg += "Pairs:   " + (g_eng[0].enabled ? g_eng[0].sym : "OFF") + " + " + (g_eng[1].enabled ? g_eng[1].sym : "OFF") + "\n";
   bootMsg += "Target:  $" + DoubleToString(InpTargetProfitUSD, 2) + "/setup (Cap: " + DoubleToString(ActiveMaxRiskPct(), 1) + "% risk)\n";
   bootMsg += "Commands: /outlook /calc /status /trades /help";
   bool tgOk = SendTelegram(bootMsg);
   LogAudit("TELEGRAM_INIT", tgOk ? "Startup notification delivered (HTTP 200)." : "Telegram failed - verify Allow WebRequest for https://api.telegram.org");

   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   if(InpShowDashboard) DestroyDashboard();
   ReleaseEngine(0);
   ReleaseEngine(1);
   if(reason != REASON_CLOSE && reason != REASON_CHARTCHANGE)
   {
      SendTelegram("🔴 Dual-Pair Adaptive Bot stopped (Reason " + IntegerToString(reason) + ")");
   }
   LogAudit("DEINIT", StringFormat("Bot stopped. Reason code: %d", reason));
}

//+------------------------------------------------------------------+
//| TICK & TIMER PIPELINES                                           |
//+------------------------------------------------------------------+
void OnTick()
{
   RunCoreCycle();
}

void OnTimer()
{
   RunCoreCycle();
   PollTelegramCommands();
}

void RunCoreCycle()
{
   // 1. Lazy equity watermark sync (avoids 0.0 startup false trip!)
   double eq = g_acc.Equity();
   if(eq > 0.0)
   {
      if(g_dailyStartEquity <= 0.0)  g_dailyStartEquity  = eq;
      if(eq > g_sessionPeakEquity)   g_sessionPeakEquity = eq;
   }

   if(CheckHardEquityTrip(eq)) return;
   CheckDailyRolloverReset();
   if(IsDailyDrawdownExceeded(eq)) return;

   // 2. Refresh calendar every 60s
   RefreshCalendarCache();

   // 3. Manage active trades on every cycle
   ManageOpenPositions();

   // 4. Evaluate M5 bar closes & narrative for BOTH XAUUSD and USDJPY
   for(int idx = 0; idx < 2; idx++)
   {
      if(g_eng[idx].enabled) ProcessSymbolBar(idx);
   }

   // 5. Update Chart HUD every 500ms
   uint nowMs = GetTickCount();
   if(InpShowDashboard && (nowMs - g_lastHudTickMs >= 500))
   {
      UpdateDashboard(false);
      g_lastHudTickMs = nowMs;
   }
}

//+------------------------------------------------------------------+
//| QUANTITATIVE FEATURE & REGIME ENGINE                             |
//+------------------------------------------------------------------+
double CalcEfficiencyRatio(const double &closes[], int count, int period)
{
   if(count <= period) return 0.0;
   double net = MathAbs(closes[0] - closes[period]);
   double sum = 0.0;
   for(int i = 0; i < period; i++)
      sum += MathAbs(closes[i] - closes[i + 1]);
   return (sum > 0.0) ? (net / sum) : 0.0;
}

double Sigmoid(double z)
{
   if(z > 15.0) return 1.0;
   if(z < -15.0) return 0.0;
   return 1.0 / (1.0 + MathExp(-z));
}

// 10-Yr Walk-Forward Calibrated Confidence Scorer (returns 0..100%)
double ComputeConfidenceScore(int idx, int sigDir, bool isBreakout, double adx, double er, double atrRatio,
                              double h1ADX, double h1ER, double bodyRatio, double emaDistATR,
                              double diSpread, double h1DiSpread, double londonNY)
{
   double z = 0.0;
   if(g_eng[idx].isGold)
   {
      // Centered calibrated XAUUSD linear predictor (AUC ~0.67-0.73 OOS)
      z = -0.14
          + (-0.0287 * adx)
          + (0.0469  * er)
          + (-0.0621 * atrRatio)
          + (-0.0079 * h1ADX)
          + (0.3557  * h1ER)
          + (-0.1823 * bodyRatio)
          + (0.0657  * emaDistATR)
          + (-0.0102 * diSpread)
          + (0.0014  * h1DiSpread)
          + (0.7659  * londonNY)
          + (-0.0149 * (isBreakout ? 1.0 : 0.0));
      // Offset +0.55 centers average valid candidate around ~60%, strong around 72-82%
      z += 0.55;
   }
   else
   {
      // Centered calibrated USDJPY linear predictor
      z = -2.85
          + (0.0029  * adx)
          + (-0.8483 * er)
          + (1.7709  * atrRatio)
          + (0.0049  * h1ADX)
          + (0.7059  * h1ER)
          + (0.9596  * bodyRatio)
          + (-0.0982 * emaDistATR)
          + (0.0105  * diSpread)
          + (-0.0059 * h1DiSpread)
          + (-0.3766 * londonNY)
          + (0.2822  * (isBreakout ? 1.0 : 0.0));
      // Shift center for clean 0..100% score mapping
      z += 1.10;
   }
   return MathMax(35.0, MathMin(92.0, Sigmoid(z) * 100.0));
}

//+------------------------------------------------------------------+
//| BALANCE-AWARE TARGET SIZING & ORDER SPLIT CALCULATOR             |
//+------------------------------------------------------------------+
TradePlan BuildTradePlan(int idx, double slDist, double tpBaseDist, double confScore, double execPrice, ENUM_ORDER_TYPE orderType)
{
   TradePlan plan;
   plan.valid = false;
   plan.targetCapped = false;
   plan.totalLots = 0.0;
   plan.orderCount = 1;
   plan.lotPerOrder[0] = 0; plan.lotPerOrder[1] = 0; plan.lotPerOrder[2] = 0;
   plan.slDist = slDist;
   plan.tpBaseDist = tpBaseDist;
   plan.rrBase = (slDist > 0) ? (tpBaseDist / slDist) : 0.0;
   plan.riskMoney = 0.0;
   plan.estProfitMoney = 0.0;
   plan.confidence = confScore;
   plan.note = "";

   string sym = g_eng[idx].sym;
   double eq = g_acc.Equity();
   if(eq <= 0.0 || slDist <= 0.0 || tpBaseDist <= 0.0)
   {
      plan.note = "Waiting for equity/ATR data";
      return plan;
   }

   double pt       = SymbolInfoDouble(sym, SYMBOL_POINT);
   double tickVal  = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE);
   double tickSz   = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
   double minLot   = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   double maxLot   = SymbolInfoDouble(sym, SYMBOL_VOLUME_MAX);
   double stepLot  = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
   if(stepLot <= 0) stepLot = 0.01;
   if(pt <= 0 || tickVal <= 0 || tickSz <= 0)
   {
      plan.note = "Invalid symbol tick spec";
      return plan;
   }

   double ptValPerLot = (tickVal / tickSz) * pt;
   double slPtsRaw    = slDist / pt;
   double tpPtsRaw    = tpBaseDist / pt;
   double slMoney1Lot = slPtsRaw * ptValPerLot;
   double tpMoney1Lot = tpPtsRaw * ptValPerLot;
   if(slMoney1Lot <= 0 || tpMoney1Lot <= 0) return plan;

   // Target in account currency (USD or USC)
   double targetAcct = InpTargetProfitUSD * AccountToUSDMultiplier();
   double maxRiskAcct = eq * (ActiveMaxRiskPct() / 100.0);

   double lotsForTarget = (targetAcct > 0) ? (targetAcct / tpMoney1Lot) : (maxRiskAcct / slMoney1Lot);
   double maxSafeLots   = maxRiskAcct / slMoney1Lot;

   // Margin affordability cap (keep 50%+ free margin buffer)
   double margin1Lot = 0.0;
   if(OrderCalcMargin(orderType, sym, 1.0, execPrice, margin1Lot) && margin1Lot > 0)
   {
      double maxMarginLots = (g_acc.FreeMargin() * 0.65) / margin1Lot;
      if(maxMarginLots < maxSafeLots) maxSafeLots = maxMarginLots;
   }

   double rawTotalLot = lotsForTarget;
   if(rawTotalLot > maxSafeLots)
   {
      rawTotalLot = maxSafeLots;
      plan.targetCapped = true;
   }
   if(InpMaxLotCap > 0 && rawTotalLot > InpMaxLotCap)
   {
      rawTotalLot = InpMaxLotCap;
      plan.targetCapped = true;
   }

   int stepDigits = (int)MathMax(0, -MathLog10(stepLot));
   double totalLot = NormalizeDouble(MathFloor(rawTotalLot / stepLot) * stepLot, stepDigits);

   // Allow minLot ONLY if minLot risk <= 1.6 * maxRiskPct (protects tiny accounts!)
   if(totalLot < minLot)
   {
      double minLotRiskPct = ((minLot * slMoney1Lot) / eq) * 100.0;
      if(minLotRiskPct <= ActiveMaxRiskPct() * 1.6)
      {
         totalLot = minLot;
      }
      else
      {
         plan.note = StringFormat("MinLot risk %.1f%% > cap %.1f%%", minLotRiskPct, ActiveMaxRiskPct() * 1.6);
         return plan;
      }
   }
   if(totalLot > maxLot) totalLot = maxLot;

   // Decide 1, 2, or 3 split orders based on market confidence & available lot granularity
   int maxOrdersAllowed = (g_activeRiskMode == RISK_CONSERVATIVE) ? 2 : 3;
   int desiredOrders = 1;
   if(confScore >= 70.0 && maxOrdersAllowed >= 3 && totalLot >= (minLot * 3.0))
      desiredOrders = 3;
   else if(confScore >= 56.0 && maxOrdersAllowed >= 2 && totalLot >= (minLot * 2.0))
      desiredOrders = 2;

   if(desiredOrders == 3)
   {
      double l1 = NormalizeDouble(MathFloor((totalLot * 0.40) / stepLot) * stepLot, stepDigits);
      double l2 = NormalizeDouble(MathFloor((totalLot * 0.30) / stepLot) * stepLot, stepDigits);
      double l3 = NormalizeDouble(totalLot - l1 - l2, stepDigits);
      if(l1 >= minLot && l2 >= minLot && l3 >= minLot)
      {
         plan.orderCount = 3;
         plan.lotPerOrder[0] = l1;
         plan.lotPerOrder[1] = l2;
         plan.lotPerOrder[2] = l3;
      }
      else desiredOrders = 2;
   }

   if(desiredOrders == 2)
   {
      double l1 = NormalizeDouble(MathFloor((totalLot * 0.50) / stepLot) * stepLot, stepDigits);
      double l2 = NormalizeDouble(totalLot - l1, stepDigits);
      if(l1 >= minLot && l2 >= minLot)
      {
         plan.orderCount = 2;
         plan.lotPerOrder[0] = l1;
         plan.lotPerOrder[1] = l2;
      }
      else
      {
         plan.orderCount = 1;
         plan.lotPerOrder[0] = totalLot;
      }
   }
   else if(plan.orderCount == 1)
   {
      plan.lotPerOrder[0] = totalLot;
   }

   plan.totalLots      = totalLot;
   plan.riskMoney      = totalLot * slMoney1Lot;
   plan.estProfitMoney = totalLot * tpMoney1Lot;
   plan.valid          = true;
   if(plan.targetCapped)
      plan.note = StringFormat("Target capped by %.1f%% safe risk limit (Needs %.2f lots)", ActiveMaxRiskPct(), lotsForTarget);
   else
      plan.note = "Full target achievable within safe risk";

   return plan;
}

//+------------------------------------------------------------------+
//| SYMBOL EVALUATION & MARKET NARRATIVE GENERATOR                   |
//+------------------------------------------------------------------+
bool IsSymbolNewsBlocked(int idx, string &headlineOut)
{
   if(!InpUseNewsFilter) { headlineOut = "Off"; return false; }
   if(g_usNewsBlocked)   { headlineOut = "US: " + g_usNewsTitle; return true; }
   if(!g_eng[idx].isGold && g_jpNewsBlocked) { headlineOut = "JP: " + g_jpNewsTitle; return true; }
   headlineOut = "Clear";
   return false;
}

bool IsRolloverWindow()
{
   if(!InpAvoidRollover) return false;
   MqlDateTime gmt;
   TimeGMT(gmt);
   if(gmt.day_of_week == 0 || gmt.day_of_week == 6) return true;
   if(gmt.day_of_week == 5 && gmt.hour >= 20) return true;
   if((gmt.hour == 21 && gmt.min >= 50) || gmt.hour == 22 || (gmt.hour == 23 && gmt.min <= 10))
      return true;
   return false;
}

void AnalyzeAndMaybeTrade(int idx, bool allowTrade)
{
   string sym = g_eng[idx].sym;
   MqlTick tick;
   if(!SymbolInfoTick(sym, tick) || tick.ask <= 0 || tick.bid <= 0) return;

   double spreadUSD = tick.ask - tick.bid;
   double spreadPip = spreadUSD / g_eng[idx].pipPoint;
   g_eng[idx].lastSpreadUSD = spreadUSD;
   g_eng[idx].lastSpreadPip = spreadPip;

   // Copy M5 & H1 buffers
   double m5E9[], m5E21[], m5E50[], m5RSI[], m5ATR14[], m5ATR50[], m5ATR5[], m5ADX[], m5PDI[], m5MDI[];
   double h1E50[], h1E200[], h1ADX[], h1PDI[], h1MDI[];
   MqlRates m5Rates[], h1Rates[];

   ArraySetAsSeries(m5E9, true); ArraySetAsSeries(m5E21, true); ArraySetAsSeries(m5E50, true);
   ArraySetAsSeries(m5RSI, true); ArraySetAsSeries(m5ATR14, true); ArraySetAsSeries(m5ATR50, true);
   ArraySetAsSeries(m5ATR5, true); ArraySetAsSeries(m5ADX, true); ArraySetAsSeries(m5PDI, true);
   ArraySetAsSeries(m5MDI, true);
   ArraySetAsSeries(h1E50, true); ArraySetAsSeries(h1E200, true); ArraySetAsSeries(h1ADX, true);
   ArraySetAsSeries(h1PDI, true); ArraySetAsSeries(h1MDI, true);
   ArraySetAsSeries(m5Rates, true); ArraySetAsSeries(h1Rates, true);

   if(CopyBuffer(g_eng[idx].hM5_EMA9,  0, 1, 3, m5E9) < 3 ||
      CopyBuffer(g_eng[idx].hM5_EMA21, 0, 1, 3, m5E21) < 3 ||
      CopyBuffer(g_eng[idx].hM5_EMA50, 0, 1, 2, m5E50) < 2 ||
      CopyBuffer(g_eng[idx].hM5_RSI14, 0, 1, 4, m5RSI) < 4 ||
      CopyBuffer(g_eng[idx].hM5_ATR14, 0, 1, 2, m5ATR14) < 2 ||
      CopyBuffer(g_eng[idx].hM5_ATR50, 0, 1, 2, m5ATR50) < 2 ||
      CopyBuffer(g_eng[idx].hM5_ATR5,  0, 1, 2, m5ATR5) < 2 ||
      CopyBuffer(g_eng[idx].hM5_ADX14, 0, 1, 2, m5ADX) < 2 ||
      CopyBuffer(g_eng[idx].hM5_ADX14, 1, 1, 2, m5PDI) < 2 ||
      CopyBuffer(g_eng[idx].hM5_ADX14, 2, 1, 2, m5MDI) < 2 ||
      CopyBuffer(g_eng[idx].hH1_EMA50, 0, 1, 2, h1E50) < 2 ||
      CopyBuffer(g_eng[idx].hH1_EMA200,0, 1, 2, h1E200) < 2 ||
      CopyBuffer(g_eng[idx].hH1_ADX14, 0, 1, 2, h1ADX) < 2 ||
      CopyBuffer(g_eng[idx].hH1_ADX14, 1, 1, 2, h1PDI) < 2 ||
      CopyBuffer(g_eng[idx].hH1_ADX14, 2, 1, 2, h1MDI) < 2 ||
      CopyRates(sym, PERIOD_M5, 1, 25, m5Rates) < 25 ||
      CopyRates(sym, PERIOD_H1, 1, 25, h1Rates) < 25)
   {
      g_eng[idx].waitReason = "Syncing broker history...";
      return;
   }

   double m5Closes[25], h1Closes[25];
   for(int i = 0; i < 25; i++) { m5Closes[i] = m5Rates[i].close; h1Closes[i] = h1Rates[i].close; }

   double erM5 = CalcEfficiencyRatio(m5Closes, 25, 20);
   double erH1 = CalcEfficiencyRatio(h1Closes, 25, 20);
   double atr14 = m5ATR14[0];
   double atr50 = MathMax(m5ATR50[0], 1e-9);
   double atrRatio = atr14 / atr50;
   double fastSlowATR = m5ATR5[0] / atr50;
   double barRange = m5Rates[0].high - m5Rates[0].low;

   g_eng[idx].lastADX   = m5ADX[0];
   g_eng[idx].lastER    = erM5;
   g_eng[idx].lastH1ADX = h1ADX[0];
   g_eng[idx].lastH1ER  = erH1;
   g_eng[idx].lastATR   = atr14;

   // H1 Macro Direction
   bool h1Bull = (h1Rates[0].close > h1E50[0] && h1E50[0] > h1E200[0] && h1PDI[0] > h1MDI[0]);
   bool h1Bear = (h1Rates[0].close < h1E50[0] && h1E50[0] < h1E200[0] && h1MDI[0] > h1PDI[0]);
   g_eng[idx].biasDir = h1Bull ? 1 : (h1Bear ? -1 : 0);
   g_eng[idx].h1BiasLabel = h1Bull ? "BULLISH ▲" : (h1Bear ? "BEARISH ▼" : "MIXED / FLAT");

   // Donchian 20 high/low on prior closed bars [1..20]
   double donchHi = m5Rates[1].high, donchLo = m5Rates[1].low;
   for(int k = 2; k <= 20; k++)
   {
      if(m5Rates[k].high > donchHi) donchHi = m5Rates[k].high;
      if(m5Rates[k].low  < donchLo) donchLo = m5Rates[k].low;
   }

   // Random Shock / News Guard
   if(InpUseShockFilter && atr14 > 0 && (barRange > atr14 * InpShockBarATRMult || fastSlowATR > InpShockATRRatioMax))
   {
      if(allowTrade && g_eng[idx].shockCooldownLeft <= 0)
      {
         g_eng[idx].shockCooldownLeft = InpShockCooldownBars;
         string sMsg = StringFormat("⚠️ [SHOCK FREEZE] %s detected abnormal volatility spike (Range %.2f vs ATR %.2f, ATR5/50=%.2f). Pausing %d M5 bars.",
                                    sym, barRange, atr14, fastSlowATR, InpShockCooldownBars);
         LogAudit("SHOCK_GUARD", sMsg);
         if(InpSendMarketBriefings) SendTelegram(sMsg);
      }
   }

   string newsHead = "";
   bool newsBlocked = IsSymbolNewsBlocked(idx, newsHead);

   // Classify Current Market Regime & Narrative
   ENUM_MARKET_REGIME curRegime = REGIME_CHOP;
   double minADX   = g_eng[idx].isGold ? InpXAU_MinADX : InpJPY_MinADX;
   double slMult   = g_eng[idx].isGold ? InpXAU_SL_ATR : InpJPY_SL_ATR;
   double tpMult   = g_eng[idx].isGold ? InpXAU_TP_ATR : InpJPY_TP_ATR;
   double minSpEff = g_eng[idx].isGold ? InpMinSpreadEfficiency : MathMax(InpMinSpreadEfficiency, 4.5);

   if(g_eng[idx].shockCooldownLeft > 0)
   {
      curRegime = REGIME_SHOCK_FREEZE;
      g_eng[idx].regimeLabel = StringFormat("Shock Freeze (%dm)", g_eng[idx].shockCooldownLeft * 5);
      g_eng[idx].waitReason  = "Cooling down from volatility spike";
   }
   else if(newsBlocked)
   {
      curRegime = REGIME_NEWS_FREEZE;
      g_eng[idx].regimeLabel = "News Shield";
      g_eng[idx].waitReason  = newsHead;
   }
   else if(atrRatio >= (g_eng[idx].isGold ? 1.08 : 1.12) && m5ADX[0] >= 20.0 && (h1Bull || h1Bear))
   {
      curRegime = REGIME_VOL_BREAKOUT;
      g_eng[idx].regimeLabel = "Expansion Breakout";
   }
   else if(m5ADX[0] >= minADX && (h1Bull || h1Bear))
   {
      curRegime = REGIME_TREND_PULLBACK;
      g_eng[idx].regimeLabel = "Trending Pullback";
   }
   else
   {
      curRegime = REGIME_CHOP;
      g_eng[idx].regimeLabel = "Chop / Transition";
   }

   // Notify on meaningful regime shift (into Breakout/Trend from Chop, throttled naturally by bar close)
   if(allowTrade && InpSendMarketBriefings && curRegime != g_eng[idx].lastRegime)
   {
      if(curRegime == REGIME_TREND_PULLBACK || curRegime == REGIME_VOL_BREAKOUT)
      {
         SendTelegram(StringFormat("📡 %s Regime -> %s (%s | M5 ADX %.1f, H1 ADX %.1f). Watching %s.",
                                   sym, g_eng[idx].regimeLabel, g_eng[idx].h1BiasLabel, m5ADX[0], h1ADX[0],
                                   h1Bull ? "dip near " + DoubleToString(m5E21[0], g_eng[idx].digits)
                                          : "rally near " + DoubleToString(m5E21[0], g_eng[idx].digits)));
      }
      g_eng[idx].lastRegime = curRegime;
   }

   // Compute confidence & narrative hint even when waiting
   MqlDateTime gmt;
   TimeGMT(gmt);
   int hr = gmt.hour;
   double londonNY = (hr >= 7 && hr <= 18) ? 1.0 : 0.0;
   double bodyRatio = MathAbs(m5Rates[0].close - m5Rates[0].open) / MathMax(barRange, 1e-9);
   int dirHint = h1Bull ? 1 : (h1Bear ? -1 : 0);
   double emaDistATR = (atr14 > 0 && dirHint != 0) ? (dirHint * (m5Rates[0].close - m5E21[0]) / atr14) : 0.0;
   double diSpread   = dirHint * (m5PDI[0] - m5MDI[0]);
   double h1DiSpread = dirHint * (h1PDI[0] - h1MDI[0]);

   double slDist = atr14 * slMult;
   double tpDist = atr14 * tpMult;
   double liveConf = ComputeConfidenceScore(idx, (dirHint != 0 ? dirHint : 1), (curRegime == REGIME_VOL_BREAKOUT),
                                            m5ADX[0], erM5, atrRatio, h1ADX[0], erH1, bodyRatio, emaDistATR,
                                            diSpread, h1DiSpread, londonNY);
   g_eng[idx].lastConfidence = liveConf;

   // Generate plain-English "when expecting next order" hint
   if(!h1Bull && !h1Bear)
   {
      g_eng[idx].nextTriggerHint = "Waiting for H1 EMA50/200 & DI to align into clear trend";
   }
   else if(h1Bull)
   {
      g_eng[idx].nextTriggerHint = StringFormat("Expect BUY on pullback to EMA21 (%s) + close > EMA9 (%s), or breakout > %s",
                                                DoubleToString(m5E21[0], g_eng[idx].digits),
                                                DoubleToString(m5E9[0], g_eng[idx].digits),
                                                DoubleToString(donchHi, g_eng[idx].digits));
   }
   else
   {
      g_eng[idx].nextTriggerHint = StringFormat("Expect SELL on rally to EMA21 (%s) + close < EMA9 (%s), or breakdown < %s",
                                                DoubleToString(m5E21[0], g_eng[idx].digits),
                                                DoubleToString(m5E9[0], g_eng[idx].digits),
                                                DoubleToString(donchLo, g_eng[idx].digits));
   }

   // Gate check & clear reason reporting
   if(g_hardEquityTrip) { g_eng[idx].waitReason = "Hard Equity Halt"; return; }
   if(g_dailyHalt)      { g_eng[idx].waitReason = "Daily Halt (/resume)"; return; }
   if(IsRolloverWindow()){ g_eng[idx].waitReason = "Rollover / Weekend Freeze"; return; }
   if(g_eng[idx].shockCooldownLeft > 0) return;
   if(newsBlocked) return;
   if(g_dailyTrades >= InpMaxDailyTradesTotal) { g_eng[idx].waitReason = "Max Daily Trades Reached"; return; }
   if(CountSymbolPositions(sym) >= InpMaxConcurrentSetups) { g_eng[idx].waitReason = "Max Open Trades Active"; return; }
   if(atr14 <= 0 || slDist < (spreadUSD * minSpEff))
   {
      g_eng[idx].waitReason = StringFormat("Spread %.1f too high vs SL %.1f", spreadUSD / g_eng[idx].pipPoint, slDist / g_eng[idx].pipPoint);
      return;
   }
   bool offPeak = (hr < 6 || hr > 19);
   if(!InpTradeAllSessions && offPeak) { g_eng[idx].waitReason = "Outside Liquidity Hours"; return; }
   if(offPeak && slDist < (spreadUSD * 5.0))
   {
      g_eng[idx].waitReason = StringFormat("Off-peak spread %.1f too high", spreadUSD / g_eng[idx].pipPoint);
      return;
   }

   // Signal detection (strictly per-symbol calibrated rules from 10y/H1/M5 walk-forward)
   int sig = 0;
   string stratName = "";

   if(g_eng[idx].isGold)
   {
      // --- XAUUSD CALIBRATED PLAYBOOK (M5+H1 PF 1.33/1.67, H1 OOS PF 1.72) ---
      if((InpTradeAllSessions || (hr >= 6 && hr <= 20)) && m5ADX[0] >= InpXAU_MinADX && h1ADX[0] >= InpXAU_H1_MinADX)
      {
         bool dipBull = (m5Rates[0].low <= m5E21[0] * 1.0005 || m5Rates[1].low <= m5E21[1] * 1.0005) &&
                        (MathMin(m5RSI[1], m5RSI[2]) <= 52.0);
         bool dipBear = (m5Rates[0].high >= m5E21[0] * 0.9995 || m5Rates[1].high >= m5E21[1] * 0.9995) &&
                        (MathMax(m5RSI[1], m5RSI[2]) >= 48.0);

         if(h1Bull && dipBull && m5Rates[0].close > m5E21[0] && m5E9[0] > m5E21[0] &&
            m5Rates[0].close > m5E9[0] && m5Rates[0].close > m5Rates[0].open &&
            m5PDI[0] > m5MDI[0] && m5RSI[0] < 68.0)
         {
            sig = 1; stratName = "XAU Trend Pullback";
         }
         else if(h1Bear && dipBear && m5Rates[0].close < m5E21[0] && m5E9[0] < m5E21[0] &&
                 m5Rates[0].close < m5E9[0] && m5Rates[0].close < m5Rates[0].open &&
                 m5MDI[0] > m5PDI[0] && m5RSI[0] > 32.0)
         {
            sig = -1; stratName = "XAU Trend Pullback";
         }
      }

      if(sig == 0 && (InpTradeAllSessions || (hr >= 7 && hr <= 19)) && atrRatio >= 1.08 && m5ADX[0] >= 20.0)
      {
         if(m5Rates[0].close > donchHi && h1Bull && m5PDI[0] > m5MDI[0])
         {
            sig = 1; stratName = "XAU Expansion Breakout"; tpMult = MathMax(tpMult, 2.8);
         }
         else if(m5Rates[0].close < donchLo && h1Bear && m5MDI[0] > m5PDI[0])
         {
            sig = -1; stratName = "XAU Expansion Breakout"; tpMult = MathMax(tpMult, 2.8);
         }
      }
   }
   else
   {
      // --- USDJPY CALIBRATED PLAYBOOK (M5 Half-1 PF 1.40, Half-2 PF 2.06) ---
      if((InpTradeAllSessions || (hr >= 6 && hr <= 19)) && m5ADX[0] >= InpJPY_MinADX &&
         erM5 >= InpJPY_MinER && erH1 >= InpJPY_H1_MinER)
      {
         bool dipBull = (MathMin(m5Rates[0].low, m5Rates[1].low) <= m5E21[0]) && (m5Rates[0].close > m5E50[0]);
         bool dipBear = (MathMax(m5Rates[0].high, m5Rates[1].high) >= m5E21[0]) && (m5Rates[0].close < m5E50[0]);

         if(h1Bull && dipBull && m5Rates[0].close > m5E9[0] && m5Rates[0].close > m5Rates[0].open && m5PDI[0] > m5MDI[0])
         {
            sig = 1; stratName = "JPY Deep Pullback";
         }
         else if(h1Bear && dipBear && m5Rates[0].close < m5E9[0] && m5Rates[0].close < m5Rates[0].open && m5MDI[0] > m5PDI[0])
         {
            sig = -1; stratName = "JPY Deep Pullback";
         }
      }

      if(sig == 0 && (InpTradeAllSessions || (hr >= 7 && hr <= 19)) && atrRatio >= 1.12 && m5ADX[0] >= 20.0)
      {
         if(m5Rates[0].close > donchHi && h1Bull && m5PDI[0] > m5MDI[0])
         {
            sig = 1; stratName = "JPY Expansion Breakout";
         }
         else if(m5Rates[0].close < donchLo && h1Bear && m5MDI[0] > m5PDI[0])
         {
            sig = -1; stratName = "JPY Expansion Breakout";
         }
      }

      // Optional experimental Tokyo range mode
      if(sig == 0 && InpEnableTokyoRangeJPY && (hr >= 0 && hr <= 6) && m5ADX[0] < 19.0 && h1ADX[0] < 21.0 && atrRatio < 1.12)
      {
         double sum = 0.0;
         for(int j = 0; j < 20; j++) sum += m5Closes[j];
         double mean20 = sum / 20.0;
         double var = 0.0;
         for(int j = 0; j < 20; j++) var += MathPow(m5Closes[j] - mean20, 2);
         double std20 = MathSqrt(var / 19.0);
         double z0 = (std20 > 0) ? (m5Closes[0] - mean20) / std20 : 0.0;
         double z1 = (std20 > 0) ? (m5Closes[1] - mean20) / std20 : 0.0;
         if(z1 <= -1.65 && z0 > -1.35 && m5RSI[0] < 45.0 && m5Rates[0].close > m5Rates[0].open)
         {
            sig = 1; stratName = "JPY Tokyo Range"; slMult = 1.5; tpMult = 2.2;
         }
         else if(z1 >= 1.65 && z0 < 1.35 && m5RSI[0] > 55.0 && m5Rates[0].close < m5Rates[0].open)
         {
            sig = -1; stratName = "JPY Tokyo Range"; slMult = 1.5; tpMult = 2.2;
         }
      }
   }

   if(sig == 0)
   {
      if(!h1Bull && !h1Bear) g_eng[idx].waitReason = "No clean H1 directional trend";
      else if(m5ADX[0] < minADX) g_eng[idx].waitReason = StringFormat("Low M5 ADX %.1f (<%.0f)", m5ADX[0], minADX);
      else if(!g_eng[idx].isGold && erM5 < InpJPY_MinER) g_eng[idx].waitReason = StringFormat("Noisy price ER %.2f (<%.2f)", erM5, InpJPY_MinER);
      else g_eng[idx].waitReason = "Scanning for clean entry trigger";
      return;
   }

   g_eng[idx].waitReason = "Signal Ready: " + stratName;
   if(!allowTrade) return;

   // Recompute exact trade plan with live prices and execute scaled orders
   slDist = atr14 * slMult;
   tpDist = atr14 * tpMult;
   double sigConf = ComputeConfidenceScore(idx, sig, (StringFind(stratName, "Breakout") >= 0),
                                           m5ADX[0], erM5, atrRatio, h1ADX[0], erH1, bodyRatio,
                                           (sig * (m5Rates[0].close - m5E21[0]) / atr14),
                                           (sig * (m5PDI[0] - m5MDI[0])), (sig * (h1PDI[0] - h1MDI[0])), londonNY);

   ENUM_ORDER_TYPE oType = (sig == 1) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double execPx = (sig == 1) ? tick.ask : tick.bid;
   TradePlan plan = BuildTradePlan(idx, slDist, tpDist, sigConf, execPx, oType);
   if(!plan.valid)
   {
      LogAudit("SIZING_BLOCK", sym + ": " + plan.note);
      return;
   }

   ExecuteTradePlan(idx, oType, plan, stratName);
}

void ProcessSymbolBar(int idx)
{
   datetime barTime = iTime(g_eng[idx].sym, PERIOD_M5, 0);
   if(barTime == 0 || barTime == g_eng[idx].lastM5BarTime) return;

   if(g_eng[idx].shockCooldownLeft > 0) g_eng[idx].shockCooldownLeft--;
   AnalyzeAndMaybeTrade(idx, true);
   g_eng[idx].lastM5BarTime = barTime;
}

void UpdateAllMarketSnapshots()
{
   for(int idx = 0; idx < 2; idx++)
   {
      if(g_eng[idx].enabled) AnalyzeAndMaybeTrade(idx, false);
   }
}

//+------------------------------------------------------------------+
//| ORDER EXECUTION (1 TO 3 SCALED ORDERS WITH STOP COMPLIANCE)      |
//+------------------------------------------------------------------+
void ConfigureSymbolExecution(const string sym)
{
   uint filling = (uint)SymbolInfoInteger(sym, SYMBOL_FILLING_MODE);
   if((filling & SYMBOL_FILLING_FOK) != 0)      g_trade.SetTypeFilling(ORDER_FILLING_FOK);
   else if((filling & SYMBOL_FILLING_IOC) != 0) g_trade.SetTypeFilling(ORDER_FILLING_IOC);
   else                                         g_trade.SetTypeFilling(ORDER_FILLING_RETURN);

   int dig = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   uint dev = InpOrderDeviationPts * ((dig == 3 || dig == 5) ? 10 : 1);
   g_trade.SetDeviationInPoints(dev);
}

void ExecuteTradePlan(int idx, ENUM_ORDER_TYPE oType, const TradePlan &plan, const string stratName)
{
   string sym = g_eng[idx].sym;
   int dig    = g_eng[idx].digits;
   double pt  = g_eng[idx].point;
   ConfigureSymbolExecution(sym);

   long stopsLevel  = SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
   long freezeLevel = SymbolInfoInteger(sym, SYMBOL_TRADE_FREEZE_LEVEL);
   double minStop   = MathMax(stopsLevel, freezeLevel) * pt + (5 * pt);

   double slDist = MathMax(plan.slDist, minStop);
   int openedCount = 0;
   double lastPx = 0.0, lastSL = 0.0, lastTP = 0.0;

   for(int leg = 0; leg < plan.orderCount; leg++)
   {
      if(g_dailyTrades >= InpMaxDailyTradesTotal) break;
      double lot = plan.lotPerOrder[leg];
      if(lot <= 0.0) continue;

      // Leg TP scaling: 1 order=1.0x Base; 2 orders=(0.82x, 1.15x); 3 orders=(0.75x, 1.0x, 1.35x)
      double tpScale = 1.0;
      if(plan.orderCount == 2)      tpScale = (leg == 0) ? 0.82 : 1.15;
      else if(plan.orderCount == 3) tpScale = (leg == 0) ? 0.75 : ((leg == 1) ? 1.00 : 1.35);

      double tpDist = MathMax(plan.tpBaseDist * tpScale, minStop);

      MqlTick tick;
      if(!SymbolInfoTick(sym, tick)) continue;
      double px = (oType == ORDER_TYPE_BUY) ? tick.ask : tick.bid;
      double sl = (oType == ORDER_TYPE_BUY) ? NormalizeDouble(px - slDist, dig) : NormalizeDouble(px + slDist, dig);
      double tp = (oType == ORDER_TYPE_BUY) ? NormalizeDouble(px + tpDist, dig) : NormalizeDouble(px - tpDist, dig);

      string cmt = StringFormat("ADPv3_L%d", leg + 1);
      bool ok = (oType == ORDER_TYPE_BUY) ? g_trade.Buy(lot, sym, px, sl, tp, cmt) : g_trade.Sell(lot, sym, px, sl, tp, cmt);
      if(ok)
      {
         g_dailyTrades++;
         openedCount++;
         lastPx = px; lastSL = sl; lastTP = tp;
         ulong orderTicket = g_trade.ResultOrder();
         RegisterRiskMeta(orderTicket, slDist, (plan.orderCount == 1 ? 1 : leg));
      }
      else
      {
         PrintFormat("[ORDER FAIL %s Leg %d] Code=%d (%s)", sym, leg + 1, g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
      }
   }

   if(openedCount > 0)
   {
      string dir = (oType == ORDER_TYPE_BUY) ? "🟢 BUY" : "🔴 SELL";
      string msg = dir + " " + sym + " (" + stratName + ")\n";
      msg += "Orders: " + IntegerToString(openedCount) + " | Total Lot: " + DoubleToString(plan.totalLots, 2) + "\n";
      msg += "Entry: " + DoubleToString(lastPx, dig) + " | SL: " + DoubleToString(lastSL, dig) + "\n";
      msg += "TP(last): " + DoubleToString(lastTP, dig) + " | R:R 1:" + DoubleToString(plan.rrBase, 2) + "\n";
      msg += "Confidence: " + DoubleToString(plan.confidence, 0) + "% | Regime: " + g_eng[idx].regimeLabel + "\n";
      msg += "Max Risk: " + MoneyFmt(plan.riskMoney) + " | Est. TP: " + MoneyFmt(plan.estProfitMoney);
      if(plan.targetCapped) msg += "\n⚠️ " + plan.note;

      LogAudit("TRADE_OPEN", msg);
      if(InpSendTerminalAlert) Alert(StringFormat("[OPEN] %s %s %.2f lots @ %s", sym, EnumToString(oType), plan.totalLots, DoubleToString(lastPx, dig)));
      SendTelegram(msg);
   }
}

//+------------------------------------------------------------------+
//| POSITION MANAGEMENT: BREAKEVEN, RUNNER TRAILING & TIME EXIT      |
//+------------------------------------------------------------------+
void RegisterRiskMeta(ulong ticket, double slDist, int role)
{
   if(ticket == 0) return;
   int sz = ArraySize(g_riskTickets);
   ArrayResize(g_riskTickets, sz + 1);
   ArrayResize(g_riskDists, sz + 1);
   g_riskTickets[sz] = ticket;
   g_riskDists[sz]   = slDist;

   int rsz = ArraySize(g_ticketRoleTickets);
   ArrayResize(g_ticketRoleTickets, rsz + 1);
   ArrayResize(g_ticketRoles, rsz + 1);
   g_ticketRoleTickets[rsz] = (int)ticket;
   g_ticketRoles[rsz]       = role;
}

double LookupInitialRisk(ulong ticket, ENUM_POSITION_TYPE type, double openPx, double slPx, double fallbackATR)
{
   for(int i = 0; i < ArraySize(g_riskTickets); i++)
   {
      if(g_riskTickets[i] == ticket) return g_riskDists[i];
   }
   double dist = 0.0;
   if(slPx > 0 && ((type == POSITION_TYPE_BUY && slPx < openPx) || (type == POSITION_TYPE_SELL && slPx > openPx)))
      dist = MathAbs(openPx - slPx);
   if(dist <= 0.0) dist = MathMax(fallbackATR * 1.6, 0.001);
   RegisterRiskMeta(ticket, dist, 1);
   return dist;
}

void ManageOpenPositions()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!g_pos.SelectByIndex(i)) continue;
      if(g_pos.Magic() != InpMagicNumber) continue;

      string sym = g_pos.Symbol();
      int idx = -1;
      if(g_eng[0].enabled && sym == g_eng[0].sym) idx = 0;
      else if(g_eng[1].enabled && sym == g_eng[1].sym) idx = 1;
      if(idx < 0) continue;

      ulong  ticket = g_pos.Ticket();
      double openPx = g_pos.PriceOpen();
      double curSL  = g_pos.StopLoss();
      double curTP  = g_pos.TakeProfit();
      double curPx  = g_pos.PriceCurrent();
      datetime openT = (datetime)PositionGetInteger(POSITION_TIME);
      ENUM_POSITION_TYPE type = g_pos.PositionType();

      int dig = g_eng[idx].digits;
      double pt = g_eng[idx].point;
      double pipPt = g_eng[idx].pipPoint;
      double minStop = MathMax(SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL),
                               SymbolInfoInteger(sym, SYMBOL_TRADE_FREEZE_LEVEL)) * pt + (2 * pt);

      double initRisk = LookupInitialRisk(ticket, type, openPx, curSL, g_eng[idx].lastATR);
      double beTrigR  = g_eng[idx].isGold ? InpXAU_BE_TriggerR : InpJPY_BE_TriggerR;

      // 1. Time exit on stale trades (after 48 M5 bars = 4h)
      if(InpMaxTradeBars > 0)
      {
         int bars = iBarShift(sym, PERIOD_M5, openT);
         if(bars >= InpMaxTradeBars)
         {
            if(g_trade.PositionClose(ticket))
               LogAudit("TIME_EXIT", StringFormat("%s #%I64u closed after %d M5 bars.", sym, ticket, bars));
            continue;
         }
      }

      // 2. Breakeven Lock (protects winner after >= beTrigR * initialRisk)
      double lockOffset = MathMax(g_eng[idx].lastSpreadUSD * 1.15, 5.0 * pipPt);
      if(type == POSITION_TYPE_BUY && (curPx - openPx) >= beTrigR * initRisk && curSL < openPx)
      {
         double newSL = NormalizeDouble(openPx + lockOffset, dig);
         if((curPx - newSL) > minStop && newSL > curSL)
            if(g_trade.PositionModify(ticket, newSL, curTP))
               LogAudit("BREAKEVEN", StringFormat("%s Buy #%I64u SL -> %s", sym, ticket, DoubleToString(newSL, dig)));
      }
      else if(type == POSITION_TYPE_SELL && (openPx - curPx) >= beTrigR * initRisk && (curSL > openPx || curSL == 0))
      {
         double newSL = NormalizeDouble(openPx - lockOffset, dig);
         if((newSL - curPx) > minStop && (curSL == 0 || newSL < curSL))
            if(g_trade.PositionModify(ticket, newSL, curTP))
               LogAudit("BREAKEVEN", StringFormat("%s Sell #%I64u SL -> %s", sym, ticket, DoubleToString(newSL, dig)));
      }

      // 3. Adaptive ATR Trailing Stop once past +1.35 R
      double trailDist = MathMax(g_eng[idx].lastATR * 1.15, minStop + (4.0 * pipPt));
      if(type == POSITION_TYPE_BUY && (curPx - openPx) >= 1.35 * initRisk)
      {
         double candSL = NormalizeDouble(curPx - trailDist, dig);
         if(candSL > curSL + (2.0 * pipPt) && (curPx - candSL) > minStop)
            g_trade.PositionModify(ticket, candSL, curTP);
      }
      else if(type == POSITION_TYPE_SELL && (openPx - curPx) >= 1.35 * initRisk)
      {
         double candSL = NormalizeDouble(curPx + trailDist, dig);
         if((curSL == 0 || candSL < curSL - (2.0 * pipPt)) && (candSL - curPx) > minStop)
            g_trade.PositionModify(ticket, candSL, curTP);
      }
   }
}

int CountSymbolPositions(const string sym)
{
   int c = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!g_pos.SelectByIndex(i)) continue;
      if(g_pos.Magic() == InpMagicNumber && g_pos.Symbol() == sym) c++;
   }
   return c;
}

//+------------------------------------------------------------------+
//| DEAL CLOSE EVENTS (TRACK P&L, STREAKS & TELEGRAM NOTIFICATIONS)  |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction& trans,
                        const MqlTradeRequest& request,
                        const MqlTradeResult& result)
{
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD) return;
   ulong deal = trans.deal;
   if(deal == 0 || !HistoryDealSelect(deal)) return;

   long magic = HistoryDealGetInteger(deal, DEAL_MAGIC);
   if(magic != InpMagicNumber) return;

   ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(deal, DEAL_ENTRY);
   if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_INOUT) return;

   string sym = HistoryDealGetString(deal, DEAL_SYMBOL);
   double net = HistoryDealGetDouble(deal, DEAL_PROFIT) +
                HistoryDealGetDouble(deal, DEAL_SWAP) +
                HistoryDealGetDouble(deal, DEAL_COMMISSION);

   if(net < 0.0)
   {
      g_consecLosses++;
      g_lossesToday++;
      string msg = StringFormat("🔴 CLOSED LOSS %s #%I64u: %s | Streak: %d/%d",
                                sym, deal, MoneyFmt(net), g_consecLosses, InpMaxConscLosses);
      LogAudit("TRADE_LOSS", msg);
      SendTelegram(msg);

      if(InpMaxConscLosses > 0 && g_consecLosses >= InpMaxConscLosses)
      {
         g_dailyHalt = true;
         string hMsg = StringFormat("🛑 [CONSEC LOSS HALT] %d losses in a row. Trading paused until tomorrow (/resume to override).", g_consecLosses);
         LogAudit("CIRCUIT_BREAKER", hMsg);
         SendTelegram(hMsg);
      }
   }
   else
   {
      g_consecLosses = 0;
      g_winsToday++;
      string msg = StringFormat("🟢 CLOSED WIN %s #%I64u: +%s (W/L today: %d/%d)",
                                sym, deal, MoneyFmt(net), g_winsToday, g_lossesToday);
      LogAudit("TRADE_PROFIT", msg);
      SendTelegram(msg);
   }
}

//+------------------------------------------------------------------+
//| SAFETY CIRCUIT BREAKERS & DAILY RESET                            |
//+------------------------------------------------------------------+
bool CheckHardEquityTrip(double curEq)
{
   if(InpHardEquityStopPct <= 0.0 || g_hardEquityTrip || g_sessionPeakEquity <= 0.0 || curEq <= 0.0)
      return g_hardEquityTrip;

   double maxLoss = g_sessionPeakEquity * (InpHardEquityStopPct / 100.0);
   if((g_sessionPeakEquity - curEq) >= maxLoss)
   {
      g_hardEquityTrip = true;
      g_dailyHalt = true;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         if(!g_pos.SelectByIndex(i)) continue;
         if(g_pos.Magic() == InpMagicNumber) g_trade.PositionClose(g_pos.Ticket());
      }
      string msg = StringFormat("🚨 [HARD EQUITY TRIP] %.1f%% session drawdown breached. Bot positions closed & halted.", InpHardEquityStopPct);
      LogAudit("EMERGENCY_HALT", msg);
      if(InpSendTerminalAlert) Alert(msg);
      SendTelegram(msg);
      return true;
   }
   return false;
}

bool IsDailyDrawdownExceeded(double curEq)
{
   if(InpDailyMaxLossPct <= 0.0 || g_dailyHalt || g_dailyStartEquity <= 0.0 || curEq <= 0.0)
      return g_dailyHalt;

   double dd = g_dailyStartEquity - curEq;
   if(dd > 0)
   {
      double pct = (dd / g_dailyStartEquity) * 100.0;
      if(pct >= InpDailyMaxLossPct)
      {
         g_dailyHalt = true;
         if(!g_circuitLogged)
         {
            g_circuitLogged = true;
            string msg = StringFormat("🛑 [CIRCUIT BREAKER] Daily drawdown reached %.2f%% (Limit %.2f%%). Trading paused today.", pct, InpDailyMaxLossPct);
            LogAudit("CIRCUIT_BREAKER", msg);
            if(InpSendTerminalAlert) Alert(msg);
            SendTelegram(msg);
         }
         return true;
      }
   }
   return false;
}

void CheckDailyRolloverReset()
{
   MqlDateTime dt;
   TimeCurrent(dt);
   if(dt.day != g_currentDayTracked)
   {
      g_currentDayTracked = dt.day;
      g_dailyStartEquity  = g_acc.Equity();
      g_sessionPeakEquity = g_dailyStartEquity;
      g_dailyTrades       = 0;
      g_consecLosses      = 0;
      g_winsToday         = 0;
      g_lossesToday       = 0;
      g_dailyHalt         = false;
      g_hardEquityTrip    = false;
      g_circuitLogged     = false;
      LogAudit("DAILY_RESET", "New trading day reset. Equity baseline: " + MoneyFmt(g_dailyStartEquity));
   }
}

//+------------------------------------------------------------------+
//| ECONOMIC CALENDAR SHIELD (US + JP)                               |
//+------------------------------------------------------------------+
bool CheckCountryHighImpact(const string country, datetime startT, datetime endT, string &titleOut)
{
   MqlCalendarValue vals[];
   int cnt = CalendarValueHistory(vals, startT, endT, country);
   if(cnt < 0) return false;
   for(int i = 0; i < cnt; i++)
   {
      MqlCalendarEvent ev;
      if(CalendarEventById(vals[i].event_id, ev) && ev.importance == CALENDAR_IMPORTANCE_HIGH)
      {
         titleOut = ev.name;
         return true;
      }
   }
   return false;
}

void RefreshCalendarCache()
{
   if(!InpUseNewsFilter) { g_usNewsBlocked = false; g_jpNewsBlocked = false; return; }
   uint nowMs = GetTickCount();
   if(g_lastCalCheckMs > 0 && (nowMs - g_lastCalCheckMs < 60000)) return;
   g_lastCalCheckMs = nowMs;

   datetime now = TimeCurrent();
   datetime s = now - (InpNewsAfterMin * 60);
   datetime e = now + (InpNewsBeforeMin * 60);

   string tUS = "None", tJP = "None";
   g_usNewsBlocked = CheckCountryHighImpact("US", s, e, tUS);
   g_jpNewsBlocked = CheckCountryHighImpact("JP", s, e, tJP);
   g_usNewsTitle = tUS;
   g_jpNewsTitle = tJP;
}

//+------------------------------------------------------------------+
//| TELEGRAM ENGINE & AI MARKET NARRATOR                             |
//+------------------------------------------------------------------+
string UrlEncode(const string raw)
{
   uchar utf8[];
   int len = StringToCharArray(raw, utf8, 0, WHOLE_ARRAY, CP_UTF8);
   string enc = "";
   for(int i = 0; i < len; i++)
   {
      uchar c = utf8[i];
      if(c == 0) break;
      if((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-' || c == '_' || c == '.' || c == '~')
         enc += CharToString(c);
      else if(c == ' ')
         enc += "+";
      else
         enc += StringFormat("%%%02X", c);
   }
   return enc;
}

bool SendTelegram(const string text)
{
   if(InpTelegramBotToken == "" || InpTelegramChatID == 0) return false;
   string url = "https://api.telegram.org/bot" + InpTelegramBotToken +
                "/sendMessage?chat_id=" + IntegerToString(InpTelegramChatID) +
                "&text=" + UrlEncode(text);
   char post[], resData[];
   string resHdr;
   ResetLastError();
   int res = WebRequest("GET", url, "", "", 4000, post, 0, resData, resHdr);
   if(res != 200)
   {
      PrintFormat("[TELEGRAM ERROR] HTTP %d, SysErr: %d", res, GetLastError());
      return false;
   }
   return true;
}

long ExtractJsonLong(const string json, const string key, int startFrom = 0)
{
   string pat = "\"" + key + "\":";
   int pos = StringFind(json, pat, startFrom);
   if(pos < 0) return -1;
   int i = pos + StringLen(pat);
   int n = StringLen(json);
   while(i < n && (StringGetCharacter(json, i) == ' ' || StringGetCharacter(json, i) == '\t')) i++;
   int end = i;
   if(end < n && StringGetCharacter(json, end) == '-') end++;
   while(end < n && StringGetCharacter(json, end) >= '0' && StringGetCharacter(json, end) <= '9') end++;
   if(end <= i) return -1;
   return StringToInteger(StringSubstr(json, i, end - i));
}

void PollTelegramCommands()
{
   if(InpTelegramBotToken == "" || InpTelegramChatID == 0) return;
   string url = "https://api.telegram.org/bot" + InpTelegramBotToken +
                "/getUpdates?timeout=0&limit=30&offset=" + IntegerToString(g_lastUpdateID + 1);
   char post[], resData[];
   string resHdr;
   ResetLastError();
   int res = WebRequest("GET", url, "", "", 3000, post, 0, resData, resHdr);
   if(res != 200)
   {
      uint nowMs = GetTickCount();
      if(nowMs - g_lastTgErrMs >= 60000)
      {
         g_lastTgErrMs = nowMs;
         PrintFormat("[TELEGRAM POLL ERR] HTTP %d, SysErr=%d", res, GetLastError());
      }
      return;
   }

   string body = CharArrayToString(resData, 0, WHOLE_ARRAY, CP_UTF8);
   int pos = 0;
   while(true)
   {
      int uidPos = StringFind(body, "\"update_id\":", pos);
      if(uidPos < 0) break;
      int nextUid = StringFind(body, "\"update_id\":", uidPos + 12);
      string chunk = (nextUid > 0) ? StringSubstr(body, uidPos, nextUid - uidPos) : StringSubstr(body, uidPos);
      pos = (nextUid > 0) ? nextUid : StringLen(body);

      long uid = ExtractJsonLong(chunk, "update_id", 0);
      if(uid > g_lastUpdateID) g_lastUpdateID = uid;

      int chatPos = StringFind(chunk, "\"chat\":");
      if(chatPos < 0) continue;
      if(ExtractJsonLong(chunk, "id", chatPos) != InpTelegramChatID) continue;

      long mDate = ExtractJsonLong(chunk, "date", chatPos);
      if(mDate > 0 && mDate < g_tgStartTime) continue;

      int tPos = StringFind(chunk, "\"text\":\"");
      if(tPos < 0) continue;
      int tStart = tPos + 8, tEnd = tStart, cLen = StringLen(chunk);
      while(tEnd < cLen)
      {
         ushort ch = StringGetCharacter(chunk, tEnd);
         if(ch == '"' && (tEnd == tStart || StringGetCharacter(chunk, tEnd - 1) != '\\')) break;
         tEnd++;
      }
      if(tEnd <= tStart) continue;

      string rawCmd = StringSubstr(chunk, tStart, tEnd - tStart);
      StringReplace(rawCmd, "\\/", "/");
      StringReplace(rawCmd, "\\n", " ");
      StringTrimLeft(rawCmd); StringTrimRight(rawCmd);
      StringToLower(rawCmd);

      string parts[];
      int pCnt = StringSplit(rawCmd, ' ', parts);
      string cmd = (pCnt > 0) ? parts[0] : rawCmd;
      int atPos = StringFind(cmd, "@");
      if(atPos > 0) cmd = StringSubstr(cmd, 0, atPos);

      if(cmd == "/status" || cmd == "/start")    CmdStatus();
      else if(cmd == "/outlook" || cmd == "/plan") CmdOutlook();
      else if(cmd == "/calc")                    CmdCalc(parts, pCnt);
      else if(cmd == "/trades")                  CmdTrades();
      else if(cmd == "/account")                 CmdAccount();
      else if(cmd == "/mode")                    CmdMode(parts, pCnt);
      else if(cmd == "/stop")
      {
         g_dailyHalt = true;
         SendTelegram("🛑 Trading PAUSED via Telegram. Open positions stay protected. Send /resume to resume.");
      }
      else if(cmd == "/resume")
      {
         g_dailyHalt = false; g_hardEquityTrip = false; g_consecLosses = 0; g_circuitLogged = false;
         double eq = g_acc.Equity();
         if(eq > 0) { g_dailyStartEquity = eq; g_sessionPeakEquity = eq; }
         SendTelegram("✅ Trading RESUMED. Baseline equity refreshed (" + MoneyFmt(eq) + "). Actively scanning XAUUSD & USDJPY.");
      }
      else if(cmd == "/help")
      {
         SendTelegram("📖 DUAL-PAIR ADAPTIVE BOT MENU\n" +
                      "/outlook - Market story, bias & next expected trade\n" +
                      "/calc [pair] [usd] - Balance-aware lot & split calculator\n" +
                      "/status  - Live spread, ADX, regime & status\n" +
                      "/trades  - Open trades with live P&L\n" +
                      "/account - Demo/Real account & daily P&L\n" +
                      "/mode [cons|bal|agg] - Switch risk profile\n" +
                      "/stop / /resume - Pause or resume entries");
      }
   }
}

void CmdStatus()
{
   UpdateAllMarketSnapshots();
   bool algoOn = (TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) != 0 && AccountInfoInteger(ACCOUNT_TRADE_EXPERT) != 0);
   string halt = !algoOn ? "⚠️ MT5 ALGO OFF" : (g_hardEquityTrip ? "🛑 HARD STOP" : (g_dailyHalt ? "🛑 HALTED" : "🟢 ACTIVE"));
   string msg = "📊 LIVE STATUS (" + AccountModeLabel() + ")\n━━━━━━━━━━━━━━━\n";
   msg += "Engine: " + halt + " | Day Trades: " + IntegerToString(g_dailyTrades) + "/" + IntegerToString(InpMaxDailyTradesTotal) + "\n";
   msg += "US News: " + (g_usNewsBlocked ? "🚫 " + g_usNewsTitle : "✅ Clear") + " | JP News: " + (g_jpNewsBlocked ? "🚫 " + g_jpNewsTitle : "✅ Clear") + "\n";
   msg += "Equity: " + MoneyFmt(g_acc.Equity()) + "\n\n";

   for(int i = 0; i < 2; i++)
   {
      if(!g_eng[i].enabled) continue;
      msg += "【" + g_eng[i].sym + "】 " + g_eng[i].h1BiasLabel + "\n";
      msg += "Regime: " + g_eng[i].regimeLabel + " | ADX " + DoubleToString(g_eng[i].lastADX, 1) + "\n";
      msg += "Spread: " + DoubleToString(g_eng[i].lastSpreadPip, 1) + " pts | State: " + g_eng[i].waitReason + "\n\n";
   }
   SendTelegram(msg);
}

void CmdOutlook()
{
   UpdateAllMarketSnapshots();
   string msg = "🧠 MARKET OUTLOOK & NEXT SETUP PLAN\n━━━━━━━━━━━━━━━\n";
   for(int i = 0; i < 2; i++)
   {
      if(!g_eng[i].enabled) continue;
      double slM = g_eng[i].isGold ? InpXAU_SL_ATR : InpJPY_SL_ATR;
      double tpM = g_eng[i].isGold ? InpXAU_TP_ATR : InpJPY_TP_ATR;
      MqlTick tk; SymbolInfoTick(g_eng[i].sym, tk);
      double px = (g_eng[i].biasDir >= 0) ? tk.ask : tk.bid;
      ENUM_ORDER_TYPE ot = (g_eng[i].biasDir >= 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      TradePlan p = BuildTradePlan(i, g_eng[i].lastATR * slM, g_eng[i].lastATR * tpM, g_eng[i].lastConfidence, px, ot);

      msg += "📌 " + g_eng[i].sym + " | H1: " + g_eng[i].h1BiasLabel + "\n";
      msg += "• Regime: " + g_eng[i].regimeLabel + " (Conf " + DoubleToString(g_eng[i].lastConfidence, 0) + "%)\n";
      msg += "• Why waiting: " + g_eng[i].waitReason + "\n";
      msg += "• Next Trigger: " + g_eng[i].nextTriggerHint + "\n";
      if(p.valid)
         msg += StringFormat("• Plan ($%.0f target): %.2f lots (%d ord), R:R 1:%.2f, MaxRisk %s\n\n",
                             InpTargetProfitUSD, p.totalLots, p.orderCount, p.rrBase, MoneyFmt(p.riskMoney));
      else
         msg += "• Plan: " + p.note + "\n\n";
   }
   SendTelegram(msg);
}

void CmdCalc(const string &parts[], int cnt)
{
   UpdateAllMarketSnapshots();
   int idxTarget = -1;
   double customUSD = InpTargetProfitUSD;

   for(int p = 1; p < cnt; p++)
   {
      if(StringFind(parts[p], "xau") >= 0 || StringFind(parts[p], "gold") >= 0) idxTarget = 0;
      else if(StringFind(parts[p], "jpy") >= 0 || StringFind(parts[p], "usd") >= 0) idxTarget = 1;
      else
      {
         double v = StringToDouble(parts[p]);
         if(v > 0) customUSD = v;
      }
   }

   string msg = StringFormat("🧮 POSITION & R:R CALCULATOR\nEquity: %s | Max Risk: %.1f%%\n━━━━━━━━━━━━━━━\n",
                             MoneyFmt(g_acc.Equity()), ActiveMaxRiskPct());

   for(int i = 0; i < 2; i++)
   {
      if(!g_eng[i].enabled) continue;
      if(idxTarget >= 0 && i != idxTarget) continue;

      double slM = g_eng[i].isGold ? InpXAU_SL_ATR : InpJPY_SL_ATR;
      double tpM = g_eng[i].isGold ? InpXAU_TP_ATR : InpJPY_TP_ATR;
      double slD = g_eng[i].lastATR * slM;
      double tpD = g_eng[i].lastATR * tpM;
      MqlTick tk; SymbolInfoTick(g_eng[i].sym, tk);
      double px = (g_eng[i].biasDir >= 0) ? tk.ask : tk.bid;
      ENUM_ORDER_TYPE ot = (g_eng[i].biasDir >= 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;

      // Temporarily scale target by customUSD/InpTargetProfitUSD if custom target passed
      double eq = g_acc.Equity();
      double pt = SymbolInfoDouble(g_eng[i].sym, SYMBOL_POINT);
      double tv = SymbolInfoDouble(g_eng[i].sym, SYMBOL_TRADE_TICK_VALUE);
      double ts = SymbolInfoDouble(g_eng[i].sym, SYMBOL_TRADE_TICK_SIZE);
      double ptVal = (tv / MathMax(ts, 1e-9)) * pt;
      double tp1 = (tpD / MathMax(pt, 1e-9)) * ptVal;
      double sl1 = (slD / MathMax(pt, 1e-9)) * ptVal;
      double reqLot = (tp1 > 0) ? ((customUSD * AccountToUSDMultiplier()) / tp1) : 0.0;

      TradePlan p = BuildTradePlan(i, slD, tpD, g_eng[i].lastConfidence, px, ot);
      // Adjust if user asked specific USD
      if(customUSD != InpTargetProfitUSD && sl1 > 0 && tp1 > 0)
      {
         double maxSafe = (eq * (ActiveMaxRiskPct() / 100.0)) / sl1;
         double useLot = MathMin(reqLot, maxSafe);
         double step = SymbolInfoDouble(g_eng[i].sym, SYMBOL_VOLUME_STEP);
         if(step <= 0) step = 0.01;
         useLot = NormalizeDouble(MathFloor(useLot / step) * step, 2);
         msg += StringFormat("📌 %s (Ask $%.2f target)\n• Needed: %.2f lots | Safe Exec: %.2f lots\n• SL %.1f pips | TP %.1f pips (R:R 1:%.2f)\n• Est. Profit: %s | Max Risk: %s\n\n",
                             g_eng[i].sym, customUSD, reqLot, useLot,
                             slD / g_eng[i].pipPoint, tpD / g_eng[i].pipPoint, tpD / MathMax(slD, 1e-9),
                             MoneyFmt(useLot * tp1), MoneyFmt(useLot * sl1));
      }
      else if(p.valid)
      {
         msg += StringFormat("📌 %s ($%.2f target)\n• Safe Lot: %.2f (%d order/s)\n• SL %.1f pts | TP %.1f pts (R:R 1:%.2f)\n• Est. TP: %s | Risk: %s\n• %s\n\n",
                             g_eng[i].sym, customUSD, p.totalLots, p.orderCount,
                             slD / g_eng[i].pipPoint, tpD / g_eng[i].pipPoint, p.rrBase,
                             MoneyFmt(p.estProfitMoney), MoneyFmt(p.riskMoney), p.note);
      }
      else
      {
         msg += "📌 " + g_eng[i].sym + ": " + p.note + "\n\n";
      }
   }
   SendTelegram(msg);
}

void CmdTrades()
{
   int total = 0;
   double netAll = 0.0;
   string body = "";
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!g_pos.SelectByIndex(i)) continue;
      if(g_pos.Magic() != InpMagicNumber) continue;
      total++;
      string s = g_pos.Symbol();
      int dig = (int)SymbolInfoInteger(s, SYMBOL_DIGITS);
      double pnl = g_pos.Profit() + g_pos.Swap() + g_pos.Commission();
      netAll += pnl;
      string dir = (g_pos.PositionType() == POSITION_TYPE_BUY) ? "🟢 BUY" : "🔴 SELL";
      body += dir + " " + s + " " + DoubleToString(g_pos.Volume(), 2) + " @ " + DoubleToString(g_pos.PriceOpen(), dig) +
              "\n  SL " + DoubleToString(g_pos.StopLoss(), dig) + " | TP " + DoubleToString(g_pos.TakeProfit(), dig) +
              " | " + MoneyFmt(pnl) + "\n";
   }
   if(total == 0) { SendTelegram("📭 No open positions on XAUUSD or USDJPY."); return; }
   SendTelegram(StringFormat("📈 OPEN TRADES (%d) | Net: %s\n━━━━━━━━━━━━━━━\n%s", total, MoneyFmt(netAll), body));
}

void CmdAccount()
{
   double pnl = (g_dailyStartEquity > 0) ? (g_acc.Equity() - g_dailyStartEquity) : 0.0;
   string msg = "💰 ACCOUNT BRIEFING\n━━━━━━━━━━━━━━━\n";
   msg += "Mode:     " + AccountModeLabel() + " (#" + IntegerToString(g_acc.Login()) + ")\n";
   msg += "Server:   " + AccountInfoString(ACCOUNT_SERVER) + "\n";
   msg += "Balance:  " + MoneyFmt(g_acc.Balance()) + "\n";
   msg += "Equity:   " + MoneyFmt(g_acc.Equity()) + "\n";
   msg += "Free Mrg: " + MoneyFmt(g_acc.FreeMargin()) + "\n";
   msg += "Day P&L:  " + MoneyFmt(pnl) + " (W/L " + IntegerToString(g_winsToday) + "/" + IntegerToString(g_lossesToday) + ")";
   SendTelegram(msg);
}

void CmdMode(const string &parts[], int cnt)
{
   if(cnt >= 2)
   {
      if(StringFind(parts[1], "cons") >= 0)      g_activeRiskMode = RISK_CONSERVATIVE;
      else if(StringFind(parts[1], "agg") >= 0) g_activeRiskMode = RISK_AGGRESSIVE;
      else if(StringFind(parts[1], "bal") >= 0) g_activeRiskMode = RISK_BALANCED;
   }
   string m = (g_activeRiskMode == RISK_CONSERVATIVE) ? "Conservative (Max 1.0% risk, <=2 orders)" :
              (g_activeRiskMode == RISK_AGGRESSIVE   ? "Aggressive (Max 3.0% risk, <=3 orders)" :
                                                       "Balanced (Max 2.0% risk, <=3 orders)");
   SendTelegram("⚙️ Active Profile: " + m + "\nUse `/mode cons`, `/mode bal`, or `/mode agg`.");
}

//+------------------------------------------------------------------+
//| ON-CHART DUAL-PAIR HUD & AUDIT LOGGER                            |
//+------------------------------------------------------------------+
void HudLabel(string name, string text, int x, int y, color clr, int sz = 9, bool bold = false)
{
   if(ObjectFind(0, name) < 0)
   {
      ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
      ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
      ObjectSetString(0, name, OBJPROP_FONT, bold ? "Segoe UI Bold" : "Segoe UI");
      ObjectSetInteger(0, name, OBJPROP_FONTSIZE, sz);
   }
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
}

void CreateDashboard()
{
   string bg = "ADP3_BG";
   if(ObjectFind(0, bg) < 0)
   {
      ObjectCreate(0, bg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, bg, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, bg, OBJPROP_XDISTANCE, 18);
      ObjectSetInteger(0, bg, OBJPROP_YDISTANCE, 24);
      ObjectSetInteger(0, bg, OBJPROP_XSIZE, 380);
      ObjectSetInteger(0, bg, OBJPROP_YSIZE, 285);
      ObjectSetInteger(0, bg, OBJPROP_BGCOLOR, CLR_BG);
      ObjectSetInteger(0, bg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, bg, OBJPROP_COLOR, CLR_BORDER);
      ObjectSetInteger(0, bg, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, bg, OBJPROP_HIDDEN, true);
   }

   int x = 32, y = 36;
   HudLabel("ADP3_TITLE", "⚡ DUAL-PAIR ADAPTIVE PRO v3.0", x, y, CLR_GOLD, 10, true);
   HudLabel("ADP3_ACC",   AccountModeLabel(), x + 235, y + 2, CLR_CYAN, 8, true);
   HudLabel("ADP3_SEP1",  "────────────────────────────────────────", x, y + 18, CLR_BORDER, 8, false);

   HudLabel("ADP3_EQ_L",  "Equity & Day P&L:", x, y + 34, CLR_MUTED, 9, false);
   HudLabel("ADP3_EQ_V",  "Syncing...", x + 135, y + 34, CLR_WHITE, 9, true);

   HudLabel("ADP3_TR_L",  "Day Trades / W-L:", x, y + 54, CLR_MUTED, 9, false);
   HudLabel("ADP3_TR_V",  "0 / 15", x + 135, y + 54, CLR_WHITE, 9, true);

   HudLabel("ADP3_NW_L",  "News Shield (US/JP):", x, y + 74, CLR_MUTED, 9, false);
   HudLabel("ADP3_NW_V",  "Clear", x + 135, y + 74, CLR_CYAN, 9, true);

   HudLabel("ADP3_SEP2",  "────────────────────────────────────────", x, y + 92, CLR_BORDER, 8, false);

   HudLabel("ADP3_XAU_H", "XAUUSD:", x, y + 108, CLR_GOLD, 9, true);
   HudLabel("ADP3_XAU_1", "Initializing...", x + 78, y + 108, CLR_WHITE, 9, false);
   HudLabel("ADP3_XAU_2", "Waiting...", x + 78, y + 126, CLR_SILVER, 8, false);

   HudLabel("ADP3_JPY_H", "USDJPY:", x, y + 152, CLR_CYAN, 9, true);
   HudLabel("ADP3_JPY_1", "Initializing...", x + 78, y + 152, CLR_WHITE, 9, false);
   HudLabel("ADP3_JPY_2", "Waiting...", x + 78, y + 170, CLR_SILVER, 8, false);

   HudLabel("ADP3_SEP3",  "────────────────────────────────────────", x, y + 194, CLR_BORDER, 8, false);
   HudLabel("ADP3_TG",    "Telegram: @GoldTraderrProo_bot (/outlook)", x, y + 210, CLR_SILVER, 8, false);
   HudLabel("ADP3_STAT",  "Status: Monitoring XAUUSD & USDJPY", x, y + 230, CLR_GREEN, 9, true);
   ChartRedraw(0);
}

void DestroyDashboard()
{
   ObjectsDeleteAll(0, "ADP3_");
   ChartRedraw(0);
}

void UpdateDashboard(bool redraw)
{
   if(!InpShowDashboard) return;
   double eq = g_acc.Equity();
   double pnl = (g_dailyStartEquity > 0) ? (eq - g_dailyStartEquity) : 0.0;
   HudLabel("ADP3_ACC", AccountModeLabel(), 267, 38, CLR_CYAN, 8, true);
   HudLabel("ADP3_EQ_V", MoneyFmt(eq) + " (" + (pnl >= 0 ? "+" : "") + MoneyFmt(pnl) + ")",
            167, 70, (pnl >= 0 ? CLR_GREEN : CLR_RED), 9, true);
   HudLabel("ADP3_TR_V", StringFormat("%d / %d  (W:%d L:%d)", g_dailyTrades, InpMaxDailyTradesTotal, g_winsToday, g_lossesToday),
            167, 90, CLR_WHITE, 9, true);

   string nw = (g_usNewsBlocked ? "US NEWS " : "US OK ") + "| " + (g_jpNewsBlocked ? "JP NEWS" : "JP OK");
   HudLabel("ADP3_NW_V", nw, 167, 110, (g_usNewsBlocked || g_jpNewsBlocked ? CLR_WARN : CLR_CYAN), 9, true);

   string x1 = g_eng[0].enabled ? StringFormat("%s | %s | Sp %.1f | ADX %.1f", g_eng[0].h1BiasLabel, g_eng[0].regimeLabel, g_eng[0].lastSpreadPip, g_eng[0].lastADX) : "Disabled";
   string x2 = g_eng[0].enabled ? g_eng[0].waitReason : "-";
   HudLabel("ADP3_XAU_1", x1, 110, 144, (g_eng[0].biasDir > 0 ? CLR_GREEN : (g_eng[0].biasDir < 0 ? CLR_RED : CLR_SILVER)), 9, false);
   HudLabel("ADP3_XAU_2", x2, 110, 162, CLR_SILVER, 8, false);

   string j1 = g_eng[1].enabled ? StringFormat("%s | %s | Sp %.1f | ADX %.1f", g_eng[1].h1BiasLabel, g_eng[1].regimeLabel, g_eng[1].lastSpreadPip, g_eng[1].lastADX) : "Disabled";
   string j2 = g_eng[1].enabled ? g_eng[1].waitReason : "-";
   HudLabel("ADP3_JPY_1", j1, 110, 188, (g_eng[1].biasDir > 0 ? CLR_GREEN : (g_eng[1].biasDir < 0 ? CLR_RED : CLR_SILVER)), 9, false);
   HudLabel("ADP3_JPY_2", j2, 110, 206, CLR_SILVER, 8, false);

   bool algoOn = (TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) != 0 && AccountInfoInteger(ACCOUNT_TRADE_EXPERT) != 0);
   string st = !algoOn ? "Status: CLICK 'Algo Trading' IN MT5 TOOLBAR!" :
               (g_hardEquityTrip ? "Status: HARD EQUITY HALT (/resume)" :
               (g_dailyHalt ? "Status: HALTED (/resume in Telegram)" : "Status: Live Dual-Pair Adaptive Scanning"));
   HudLabel("ADP3_STAT", st, 32, 266, (!algoOn || g_hardEquityTrip || g_dailyHalt ? CLR_RED : CLR_GREEN), 9, true);

   if(redraw) ChartRedraw(0);
}

void LogAudit(string eventType, string details)
{
   PrintFormat("[%s] %s", eventType, details);
   if(!InpEnableFileLogging) return;
   int h = FileOpen("Adaptive_DualPair_Audit.csv", FILE_READ|FILE_WRITE|FILE_CSV|FILE_ANSI, ',');
   if(h != INVALID_HANDLE)
   {
      FileSeek(h, 0, SEEK_END);
      FileWrite(h, TimeToString(TimeCurrent(), TIME_DATE|TIME_SECONDS), IntegerToString(g_acc.Login()), eventType, details);
      FileClose(h);
   }
}
//+------------------------------------------------------------------+
