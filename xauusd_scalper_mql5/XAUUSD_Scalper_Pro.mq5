//+------------------------------------------------------------------+
//|                                           XAUUSD_Scalper_Pro.mq5 |
//|                               Copyright 2026, Antigravity Algorithmic Trading |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+
#property copyright   "Copyright 2026, Antigravity Algorithmic Trading"
#property link        "https://www.mql5.com"
#property version     "2.11"
#property description "Institutional-Grade XAUUSD Scalping Engine for MetaTrader 5"
#property description "Features: Multi-EMA Trend, Validated RSI Pullback, ADX Regime Filter,"
#property description "ATR Dynamic Stops & Min-Stop Guard, Spread Shield, Throttled Calendar API,"
#property description "Partial Close Scaling, Consecutive Loss Limiter, Hard Equity Stop, Multi-Trade Pyramiding, Basket Exit, Low-CPU HUD."

//--- Standard Libraries
#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#include <Trade\SymbolInfo.mqh>
#include <Trade\AccountInfo.mqh>

//--- Safe Universal Color Definitions (Independent of MT5 Build Constants)
#define CLR_ACCENT_GOLD   C'255,215,0'
#define CLR_NEUTRAL_SLV   C'192,192,192'
#define CLR_MUTED_GRAY    C'140,150,170'
#define CLR_TEXT_WHITE    C'240,240,240'
#define CLR_PANEL_BG      C'18,22,30'
#define CLR_PANEL_BORDER  C'45,55,75'
#define CLR_STATUS_LIME   C'46,204,113'
#define CLR_STATUS_TOMATO C'231,76,60'
#define CLR_STATUS_AQUA   C'52,152,219'
#define CLR_STATUS_WARN   C'243,156,18'

//+------------------------------------------------------------------+
//| ENUMS & DEFINITIONS                                              |
//+------------------------------------------------------------------+
enum ENUM_LOT_MODE
{
   LOT_MODE_DYNAMIC  = 0, // Dynamic Risk % per Trade
   LOT_MODE_FIXED    = 1, // Fixed Lot Size
   LOT_MODE_ADAPTIVE = 2  // Adaptive (0.10 - 0.30 by ADX Trend Strength)
};

//+------------------------------------------------------------------+
//| INPUT PARAMETERS                                                 |
//+------------------------------------------------------------------+
sinput string   s0 = "========== STRATEGY & TREND REGIME ==========";
input int       InpFastEMAPeriod     = 9;            // Fast EMA Period (Reaction line)
input int       InpMediumEMAPeriod   = 21;           // Medium EMA Period (Dynamic S/R line)
input int       InpTrendEMAPeriod    = 200;          // Trend EMA Period (Macro directional bias)
input bool      InpStrictAlignment   = false;        // Strict Mode (Require price above/below all 3 EMAs)
input bool      InpUseADXFilter      = true;         // Enable ADX Trend Strength Filter
input int       InpADXPeriod         = 14;           // ADX Period
input double    InpMinADXLevel       = 22.0;         // Minimum ADX to allow entries (Avoids dead chop)

sinput string   s1 = "========== MOMENTUM & PULLBACK VALIDATION ==========";
input int       InpRSIPeriod         = 14;           // RSI Period
input double    InpRSIUpperLevel     = 55.0;         // RSI Bullish Confirmation Cross
input double    InpRSILowerLevel     = 45.0;         // RSI Bearish Confirmation Cross
input double    InpRSIPullbackMin    = 48.0;         // Max RSI level for Bullish Pullback qualification
input double    InpRSIPullbackMax    = 52.0;         // Min RSI level for Bearish Pullback qualification
input int       InpATRPeriod         = 14;           // ATR Period (Dynamic Volatility)
input double    InpATRMultiplierSL   = 1.5;          // ATR Multiplier for Stop Loss
input double    InpATRMultiplierTP   = 2.5;          // ATR Multiplier for Take Profit

sinput string   s2 = "========== RISK & CAPITAL PRESERVATION ==========";
input ENUM_LOT_MODE InpLotMode       = LOT_MODE_FIXED; // Lot Sizing Mode
input double    InpRiskPercent       = 0.0;          // Risk % per trade (if Dynamic, 0 = Disabled)
input double    InpFixedLotSize      = 0.1;          // Fixed Lot Size (0.1 - 0.3 on cent account)
input double    InpMaxSpreadPoints   = 45.0;         // Max Allowed Spread in Pip-Pts (10 pts = $0.10)
input double    InpDailyMaxLossPct   = 3.0;          // Daily Drawdown Circuit Breaker % (0 = Off)
input double    InpHardEquityStopPct = 8.0;          // Hard Emergency Equity Stop % (0 = Off)
input int       InpMaxOpenTrades     = 3;            // Max concurrent open trades (all directions)
input int       InpMaxDailyTrades    = 15;           // Max trades allowed per day (Overtrading guard)
input int       InpMaxConscLosses    = 5;            // Max consecutive losses before day halt

sinput string   s3 = "========== MULTI-TRADE & BASKET EXIT ==========";
input int       InpMaxSameDirectionTrades = 3;       // Max trades per direction (pyramiding on same signal)
input bool      InpUseBasketExit         = true;     // Enable Basket Profit Exit (Close all at target)
input double    InpBasketTargetUSD       = 2.0;      // Close ALL positions when combined profit >= $USD
input double    InpBasketTargetR         = 0.0;      // Basket target in R multiples (0 = disabled, use USD only)

sinput string   s4 = "========== POSITION MANAGEMENT & RUNNERS ==========";
input bool      InpUseBreakeven      = true;         // Enable Breakeven
input double    InpBreakevenTriggerR = 0.8;          // Move to BE at profit = (x * Initial Risk)
input double    InpBreakevenLockPts  = 10.0;         // Points to lock above entry price
input bool      InpUseTrailingStop   = true;         // Enable Trailing Stop
input double    InpTrailingStartR    = 1.0;          // Start Trailing at profit = (x * Initial Risk)
input double    InpTrailingStepPts   = 15.0;         // Trailing distance behind market in points
input bool      InpUsePartialClose   = true;         // Enable Partial Profit Taking (Scale out 50%)
input double    InpPartialCloseR     = 1.5;          // Take 50% profit at (x * Initial Risk)
input int       InpMaxTradeBars      = 40;           // Max trade duration in bars (0 = disabled)

sinput string   s5 = "========== TIME, NEWS & VOLATILITY FILTERS ==========";
input bool      InpUseTimeFilter     = false;        // Enable Trading Session Filter (false = 24/5 All Sessions)
input int       InpStartHourGMT      = 0;            // Session Start Hour (GMT)
input int       InpEndHourGMT        = 24;           // Session End Hour (GMT)
input bool      InpAvoidRollover     = true;         // Block trading during 21:50-23:10 GMT
input bool      InpUseNewsFilter     = true;         // Enable High-Impact US News Shield
input int       InpNewsBeforeMinutes = 30;           // Freeze trading X minutes before news
input int       InpNewsAfterMinutes  = 30;           // Resume trading X minutes after news
input bool      InpUseShockFilter    = true;         // Volatility Shock Guard (Abnormal expansion)
input double    InpShockMultiplier   = 2.5;          // Bar size vs ATR to trigger shock freeze

sinput string   s6 = "========== NOTIFICATIONS & OPERATIONS ==========";
input bool      InpShowDashboard     = true;         // Show Live On-Chart HUD
input int       InpDashboardX        = 20;           // Dashboard X Position
input int       InpDashboardY        = 30;           // Dashboard Y Position
input bool      InpSendPushAlerts    = false;        // Send Mobile Push Notifications
input bool      InpSendTerminalAlert = true;         // Send MT5 Terminal Pop-Up Alerts
input bool      InpEnableFileLogging = true;         // Write audit logs to MQL5/Files
input ulong     InpMagicNumber       = 777999;       // Unique Magic Number
input uint      InpOrderDeviation    = 20;           // Slippage tolerance in Points
input string    InpTradeComment      = "XAUUSD_Scalp"; // Max 31 characters

// --- Telegram Notifications ---
input string    InpTelegramBotToken  = "9230133818:AAGFvSX2GoXUrGu-oA-smPZAq6t9ziSyQBA"; // Telegram Bot Token
input long      InpTelegramChatID    = 8693715653;    // Telegram Chat ID

//+------------------------------------------------------------------+
//| GLOBAL OBJECTS & STATE VARIABLES                                 |
//+------------------------------------------------------------------+
CTrade          trade;
CPositionInfo   posInfo;
CSymbolInfo     symInfo;
CAccountInfo    accInfo;

int             handleFastEMA  = INVALID_HANDLE;
int             handleMedEMA   = INVALID_HANDLE;
int             handleTrendEMA = INVALID_HANDLE;
int             handleRSI      = INVALID_HANDLE;
int             handleATR      = INVALID_HANDLE;
int             handleADX      = INVALID_HANDLE;

datetime        lastBarProcessedTime = 0;
datetime        lastSignalBarTime    = 0;            // Track last signal bar to avoid spam
double          dailyStartEquity     = 0.0;
double          sessionPeakEquity    = 0.0;
int             currentDayTracked    = -1;
int             dailyTradeCount      = 0;
int             consecutiveLossCount = 0;
bool            dailyHaltActive      = false;
bool            hardEquityTripActive = false;
bool            circuitAlertLogged   = false;

// Throttling timers
uint            lastDashboardTickMs  = 0;
uint            lastCalendarCheckMs  = 0;
bool            cachedNewsBlocked    = false;
string          cachedNewsHeadline   = "None";

// Partial close & initial risk tracking per ticket
ulong           partiallyClosedTickets[];
ulong           trackedRiskTickets[];
double          trackedRiskDistances[];

// Telegram polling state
long            lastTelegramUpdateID = 0;
long            telegramStartTime    = 0;
uint            lastTelegramErrLogMs = 0;

//+------------------------------------------------------------------+
//| GOLD PIP-POINT NORMALIZER (3-digit/5-digit compatibility)        |
//+------------------------------------------------------------------+
double PipPoint()
{
   // 10 pip-pts = $0.10 whether broker uses 2 digits (0.01) or 3 digits (0.001)
   return (_Digits == 3 || _Digits == 5) ? (_Point * 10.0) : _Point;
}

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   // 1. Verify and refresh symbol data
   if(!symInfo.Name(_Symbol))
   {
      Print("[INIT ERROR] Failed to bind to symbol: ", _Symbol);
      return INIT_FAILED;
   }
   if(!symInfo.Refresh())
   {
      Print("[INIT ERROR] Initial symbol quote refresh failed for: ", _Symbol);
      return INIT_FAILED;
   }

   // 2. Validate gold tick calculations
   double tickVal = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double tickSz  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tickVal <= 0 || tickSz <= 0 || _Point <= 0)
   {
      Print("[INIT ERROR] Invalid broker specification parameters detected.");
      return INIT_FAILED;
   }

   // 3. Configure Trade Controller
   trade.SetExpertMagicNumber(InpMagicNumber);
   uint scaledDev = InpOrderDeviation * ((_Digits == 3 || _Digits == 5) ? 10 : 1);
   trade.SetDeviationInPoints(scaledDev);
   ConfigureFillingMode();

   // 4. Initialize Indicators
   handleFastEMA  = iMA(_Symbol, _Period, InpFastEMAPeriod, 0, MODE_EMA, PRICE_CLOSE);
   handleMedEMA   = iMA(_Symbol, _Period, InpMediumEMAPeriod, 0, MODE_EMA, PRICE_CLOSE);
   handleTrendEMA = iMA(_Symbol, _Period, InpTrendEMAPeriod, 0, MODE_EMA, PRICE_CLOSE);
   handleRSI      = iRSI(_Symbol, _Period, InpRSIPeriod, PRICE_CLOSE);
   handleATR      = iATR(_Symbol, _Period, InpATRPeriod);
   if(InpUseADXFilter)
   {
      handleADX   = iADX(_Symbol, _Period, InpADXPeriod);
   }

   if(handleFastEMA == INVALID_HANDLE || handleMedEMA == INVALID_HANDLE ||
      handleTrendEMA == INVALID_HANDLE || handleRSI == INVALID_HANDLE ||
      handleATR == INVALID_HANDLE || (InpUseADXFilter && handleADX == INVALID_HANDLE))
   {
      Print("[INIT ERROR] Indicator handle allocation failed. Verify terminal memory.");
      return INIT_FAILED;
   }

   // 5. Initialize Account Tracking State
   dailyStartEquity     = accInfo.Equity();
   sessionPeakEquity    = dailyStartEquity;
   MqlDateTime dt;
   TimeCurrent(dt);
   currentDayTracked    = dt.day;
   dailyTradeCount      = 0;
   consecutiveLossCount = 0;
   dailyHaltActive      = false;
   hardEquityTripActive = false;
   circuitAlertLogged   = false;
   lastSignalBarTime    = 0;
   ArrayResize(partiallyClosedTickets, 0);
   ArrayResize(trackedRiskTickets, 0);
   ArrayResize(trackedRiskDistances, 0);

   // 6. Initialize Graphical Dashboard
   if(InpShowDashboard)
   {
      CreateDashboard();
      UpdateDashboard(true);
   }

   LogAudit("INIT", StringFormat("Bot initialized on %s (%s, %d digits). Magic: %d | MaxOpen: %d | MaxDaily: %d | Basket: %s @ $%.2f | Lot: %.2f",
                  _Symbol, EnumToString(_Period), _Digits, InpMagicNumber,
                  InpMaxOpenTrades, InpMaxDailyTrades,
                  (InpUseBasketExit ? "ON" : "OFF"), InpBasketTargetUSD, InpFixedLotSize));

   // Start Telegram polling timer (every 3 seconds)
   telegramStartTime = (long)TimeGMT() - 60;
   EventSetTimer(3);
   bool tgOk = SendTelegram("🤖 XAUUSD Scalper PRO is ONLINE\nSymbol: " + _Symbol +
                            "\nLot: " + DoubleToString(InpFixedLotSize, 2) +
                            "\nMax Open: " + IntegerToString(InpMaxOpenTrades) +
                            "\nMax Trades/Day: " + IntegerToString(InpMaxDailyTrades) +
                            "\nType /status to check the bot anytime.");
   LogAudit("TELEGRAM_INIT", tgOk ? "Startup notification sent to Telegram (HTTP 200)." : "Startup Telegram WebRequest failed - verify Tools->Options->Expert Advisors->Allow WebRequest for https://api.telegram.org");

   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   EventKillTimer();

   if(InpShowDashboard)
   {
      DestroyDashboard();
   }

   IndicatorRelease(handleFastEMA);
   IndicatorRelease(handleMedEMA);
   IndicatorRelease(handleTrendEMA);
   IndicatorRelease(handleRSI);
   IndicatorRelease(handleATR);
   if(handleADX != INVALID_HANDLE) IndicatorRelease(handleADX);

   if(reason != REASON_CLOSE && reason != REASON_CHARTCHANGE)
   {
      SendTelegram("🔴 XAUUSD Scalper PRO stopped (Reason: " + IntegerToString(reason) + ")");
   }
   LogAudit("DEINIT", StringFormat("Bot removed. Reason code: %d", reason));
}

//+------------------------------------------------------------------+
//| HELPER: Parse integer field inside JSON slice                    |
//+------------------------------------------------------------------+
long ExtractJsonLong(const string json, const string key, int startFrom = 0)
{
   string pattern = "\"" + key + "\":";
   int pos = StringFind(json, pattern, startFrom);
   if(pos < 0) return -1;

   int i = pos + StringLen(pattern);
   int len = StringLen(json);
   while(i < len && (StringGetCharacter(json, i) == ' ' || StringGetCharacter(json, i) == '\t')) i++;

   int end = i;
   if(end < len && StringGetCharacter(json, end) == '-') end++;
   while(end < len)
   {
      ushort ch = StringGetCharacter(json, end);
      if(ch < '0' || ch > '9') break;
      end++;
   }
   if(end <= i) return -1;
   return StringToInteger(StringSubstr(json, i, end - i));
}

//+------------------------------------------------------------------+
//| TELEGRAM COMMAND POLLING (Runs every 3 seconds via OnTimer)      |
//+------------------------------------------------------------------+
void OnTimer()
{
   if(InpTelegramBotToken == "" || InpTelegramChatID == 0) return;

   string url = "https://api.telegram.org/bot" + InpTelegramBotToken +
                "/getUpdates?timeout=0&limit=50&offset=" + IntegerToString(lastTelegramUpdateID + 1);

   char   postData[];
   char   resultData[];
   string resultHeaders;

   ResetLastError();
   int res = WebRequest("GET", url, "", "", 3000, postData, 0, resultData, resultHeaders);
   if(res != 200)
   {
      uint nowMs = GetTickCount();
      if(nowMs - lastTelegramErrLogMs >= 60000)
      {
         lastTelegramErrLogMs = nowMs;
         PrintFormat("[TELEGRAM POLL ERROR] HTTP %d, SysErr: %d (Check Allow WebRequest for https://api.telegram.org)", res, GetLastError());
      }
      return;
   }

   string body = CharArrayToString(resultData, 0, WHOLE_ARRAY, CP_UTF8);

   int searchPos = 0;
   while(true)
   {
      int uidPos = StringFind(body, "\"update_id\":", searchPos);
      if(uidPos < 0) break;

      int nextUpdate = StringFind(body, "\"update_id\":", uidPos + 12);
      string chunk = (nextUpdate > 0) ? StringSubstr(body, uidPos, nextUpdate - uidPos) : StringSubstr(body, uidPos);

      long updateID = ExtractJsonLong(chunk, "update_id", 0);
      if(updateID > lastTelegramUpdateID) lastTelegramUpdateID = updateID;

      searchPos = (nextUpdate > 0) ? nextUpdate : (int)StringLen(body);

      // Authorize only configured chat ID
      int chatKeyPos = StringFind(chunk, "\"chat\":");
      if(chatKeyPos < 0) continue;
      long chatID = ExtractJsonLong(chunk, "id", chatKeyPos);
      if(chatID != InpTelegramChatID) continue;

      // Ignore old stale queued commands from before startup
      long msgDate = ExtractJsonLong(chunk, "date", chatKeyPos);
      if(msgDate > 0 && msgDate < telegramStartTime) continue;

      // Extract "text":"..."
      int textPos = StringFind(chunk, "\"text\":\"");
      if(textPos < 0) continue;

      int textStart = textPos + 8;
      int textEnd   = textStart;
      int chunkLen  = StringLen(chunk);
      while(textEnd < chunkLen)
      {
         ushort ch = StringGetCharacter(chunk, textEnd);
         if(ch == '"' && (textEnd == textStart || StringGetCharacter(chunk, textEnd - 1) != '\\')) break;
         textEnd++;
      }
      if(textEnd <= textStart) continue;

      string cmd = StringSubstr(chunk, textStart, textEnd - textStart);
      StringReplace(cmd, "\\/", "/");
      StringReplace(cmd, "\\n", " ");
      StringToLower(cmd);
      StringTrimLeft(cmd);
      StringTrimRight(cmd);

      // Strip @BotUsername if sent via group/command autocomplete
      int spacePos = StringFind(cmd, " ");
      if(spacePos > 0) cmd = StringSubstr(cmd, 0, spacePos);
      int atPos = StringFind(cmd, "@");
      if(atPos > 0) cmd = StringSubstr(cmd, 0, atPos);

      // ---- COMMAND HANDLER ----
      if(cmd == "/status" || cmd == "/start")
      {
         HandleCmdStatus();
      }
      else if(cmd == "/trades")
      {
         HandleCmdTrades();
      }
      else if(cmd == "/equity")
      {
         HandleCmdEquity();
      }
      else if(cmd == "/stop")
      {
         dailyHaltActive = true;
         SendTelegram("🛑 Trading HALTED by Telegram command.\nBot will not open new trades today.\nSend /resume to restart.");
         LogAudit("TELEGRAM_CMD", "Trading halted by /stop command.");
      }
      else if(cmd == "/resume")
      {
         dailyHaltActive      = false;
         hardEquityTripActive = false;
         consecutiveLossCount = 0;
         circuitAlertLogged   = false;
         double curEq = accInfo.Equity();
         if(curEq > 0.0)
         {
            dailyStartEquity  = curEq;
            sessionPeakEquity = curEq;
         }
         SendTelegram("✅ Trading RESUMED by Telegram command.\nEquity baseline refreshed. Bot is actively scanning for signals.");
         LogAudit("TELEGRAM_CMD", "Trading resumed by /resume command.");
      }
      else if(cmd == "/help")
      {
         string helpMsg = "📖 Available Commands:\n";
         helpMsg += "/status  - Bot status & market conditions\n";
         helpMsg += "/trades  - List open positions\n";
         helpMsg += "/equity  - Balance & equity info\n";
         helpMsg += "/stop    - Halt trading for the day\n";
         helpMsg += "/resume  - Resume trading\n";
         helpMsg += "/help    - Show this menu";
         SendTelegram(helpMsg);
      }
      else if(StringGetCharacter(cmd, 0) == '/')
      {
         SendTelegram("❓ Unknown command. Send /help for available commands.");
      }
   }
}

//--- Status command response
void HandleCmdStatus()
{
   symInfo.RefreshRates();
   double pipPt     = PipPoint();
   double spreadUSD = symInfo.Ask() - symInfo.Bid();
   double spreadPip = (pipPt > 0) ? (spreadUSD / pipPt) : 0.0;
   string spreadStr = StringFormat("%.1f pts ($%.2f)", spreadPip, spreadUSD);
   if(spreadPip > InpMaxSpreadPoints) spreadStr += " [WIDE]";
   else spreadStr += " [OK]";

   string session    = IsTradingSessionValid() ? "✅ Active" : "🚫 Closed";
   string news       = IsHighImpactNewsActive() ? "🚫 News Block" : "✅ Clear";
   string halt       = hardEquityTripActive ? "🛑 HARD EQUITY HALT" : (dailyHaltActive ? "🛑 HALTED" : "🟢 RUNNING");
   int    openTrades = CountBotPositions();

   double adxVal = 0.0;
   if(InpUseADXFilter && handleADX != INVALID_HANDLE)
   {
      double adxBuf[1];
      if(CopyBuffer(handleADX, 0, 1, 1, adxBuf) >= 1) adxVal = adxBuf[0];
   }

   string msg = "📊 BOT STATUS\n";
   msg += "---------------\n";
   msg += "Status:     " + halt + "\n";
   msg += "Symbol:     " + _Symbol + " (" + EnumToString(_Period) + ")\n";
   msg += "Session:    " + session + "\n";
   msg += "News:       " + news + "\n";
   msg += "Spread:     " + spreadStr + "\n";
   msg += "ADX:        " + DoubleToString(adxVal, 1) + (adxVal >= InpMinADXLevel ? " (Trending)" : " (Chop)") + "\n";
   msg += "Open:       " + IntegerToString(openTrades) + "/" + IntegerToString(InpMaxOpenTrades) + "\n";
   msg += "Day Trades: " + IntegerToString(dailyTradeCount) + "/" + IntegerToString(InpMaxDailyTrades) + "\n";
   msg += "Con. Losses:" + IntegerToString(consecutiveLossCount) + "/" + IntegerToString(InpMaxConscLosses) + "\n";
   msg += "Equity:     " + DoubleToString(accInfo.Equity(), 2) + " " + accInfo.Currency();
   SendTelegram(msg);
}

//--- Trades command response
void HandleCmdTrades()
{
   symInfo.RefreshRates();
   int total = CountBotPositions();
   if(total == 0)
   {
      SendTelegram("📭 No open positions right now.");
      return;
   }

   string curr = accInfo.Currency();
   string msg = "📈 OPEN POSITIONS (" + IntegerToString(total) + ")\n---------------\n";
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!posInfo.SelectByIndex(i)) continue;
      if(posInfo.Symbol() != _Symbol || posInfo.Magic() != InpMagicNumber) continue;

      string dir    = (posInfo.PositionType() == POSITION_TYPE_BUY) ? "🟢 BUY" : "🔴 SELL";
      double netPnl = posInfo.Profit() + posInfo.Swap() + posInfo.Commission();
      string profit = DoubleToString(netPnl, 2);
      string lot    = DoubleToString(posInfo.Volume(), 2);
      string entry  = DoubleToString(posInfo.PriceOpen(), _Digits);
      string sl     = DoubleToString(posInfo.StopLoss(), _Digits);
      string tp     = DoubleToString(posInfo.TakeProfit(), _Digits);

      msg += dir + " | Lot:" + lot + " | Entry:" + entry + "\n";
      msg += "SL:" + sl + " TP:" + tp + " P&L:" + profit + " " + curr + "\n\n";
   }
   SendTelegram(msg);
}

//--- Equity command response
void HandleCmdEquity()
{
   double balance    = accInfo.Balance();
   double equity     = accInfo.Equity();
   double margin     = accInfo.Margin();
   double freeMargin = accInfo.FreeMargin();
   double dailyPnL   = (dailyStartEquity > 0) ? (equity - dailyStartEquity) : 0.0;
   string pnlIcon    = (dailyPnL >= 0) ? "🟢" : "🔴";
   string curr       = accInfo.Currency();

   string msg = "💰 ACCOUNT INFO (" + curr + ")\n";
   msg += "---------------\n";
   msg += "Balance:   " + DoubleToString(balance, 2) + "\n";
   msg += "Equity:    " + DoubleToString(equity, 2) + "\n";
   msg += "Margin:    " + DoubleToString(margin, 2) + "\n";
   msg += "Free Mrg:  " + DoubleToString(freeMargin, 2) + "\n";
   msg += pnlIcon + " Day P&L: " + DoubleToString(dailyPnL, 2);
   SendTelegram(msg);
}

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   // 1. Refresh Rates with error check
   if(!symInfo.RefreshRates()) return;

   // 2. Track high watermark & emergency hard equity stop (Checked every tick)
   double currentEquity = accInfo.Equity();
   if(currentEquity > 0.0)
   {
      if(dailyStartEquity <= 0.0) dailyStartEquity = currentEquity;
      if(currentEquity > sessionPeakEquity) sessionPeakEquity = currentEquity;
   }
   
   if(CheckHardEquityTrip(currentEquity))
   {
      return; // All trades closed, bot permanently halted for session
   }

   // 3. New-day rollover check
   CheckDailyRolloverReset();

   // 4. Daily drawdown circuit breaker check
   if(IsDailyDrawdownExceeded(currentEquity))
   {
      return;
   }

   // 5. Manage active positions (BE, Trailing Stop, Partial Close, Time Exit)
   ManageActivePositions();

   // 6. Basket Profit Exit (Close all positions when combined target hit)
   ManageBasketExit();

   // 7. Update On-Chart HUD (Throttled to 500ms to preserve CPU)
   uint nowMs = GetTickCount();
   if(InpShowDashboard && (nowMs - lastDashboardTickMs >= 500))
   {
      UpdateDashboard(false);
      lastDashboardTickMs = nowMs;
   }

   // 8. NEW BAR GATE: Scalp signal evaluation happens strictly once per completed bar
   datetime currentBarTime = iTime(_Symbol, _Period, 0);
   if(currentBarTime == lastBarProcessedTime)
   {
      return; // Current bar is still forming
   }

   // 9. Filters checked once per bar
   if(dailyHaltActive) return;

   if(InpMaxDailyTrades > 0 && dailyTradeCount >= InpMaxDailyTrades)
   {
      return;
   }

   if(InpMaxConscLosses > 0 && consecutiveLossCount >= InpMaxConscLosses)
   {
      return;
   }

   double currentSpread = (symInfo.Ask() - symInfo.Bid()) / PipPoint();
   if(currentSpread > InpMaxSpreadPoints)
   {
      return;
   }

   if(!IsTradingSessionValid()) return;

   if(IsHighImpactNewsActive()) return;

   if(CountBotPositions() >= InpMaxOpenTrades)
   {
      lastBarProcessedTime = currentBarTime;
      return;
   }

   // 10. Evaluate Scalping Entries on closed candle (Bar 1)
   EvaluateScalpSignals();

   // Update bar gate pointer
   lastBarProcessedTime = currentBarTime;
}

//+------------------------------------------------------------------+
//| TradeTransaction event handler (Tracks Deal Exits & Loss Streaks)|
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction& trans,
                         const MqlTradeRequest& request,
                         const MqlTradeResult& result)
{
   if(trans.type == TRADE_TRANSACTION_DEAL_ADD)
   {
      ulong dealTicket = trans.deal;
      if(dealTicket > 0 && HistoryDealSelect(dealTicket))
      {
         long dealMagic = HistoryDealGetInteger(dealTicket, DEAL_MAGIC);
         string dealSymbol = HistoryDealGetString(dealTicket, DEAL_SYMBOL);
         ENUM_DEAL_ENTRY dealEntry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(dealTicket, DEAL_ENTRY);

         if(dealMagic == InpMagicNumber && dealSymbol == _Symbol)
         {
            // Only evaluate closing deals (DEAL_ENTRY_OUT or DEAL_ENTRY_INOUT)
            if(dealEntry == DEAL_ENTRY_OUT || dealEntry == DEAL_ENTRY_INOUT)
            {
               double dealProfit = HistoryDealGetDouble(dealTicket, DEAL_PROFIT);
               double dealSwap   = HistoryDealGetDouble(dealTicket, DEAL_SWAP);
               double dealComm   = HistoryDealGetDouble(dealTicket, DEAL_COMMISSION);
               double netProfit  = dealProfit + dealSwap + dealComm;

               if(netProfit < 0.0)
               {
                  consecutiveLossCount++;
                  string lossMsg = StringFormat("Deal #%d closed at LOSS: %.2f %s. Consecutive losses: %d/%d",
                                                dealTicket, netProfit, accInfo.Currency(), consecutiveLossCount, InpMaxConscLosses);
                  LogAudit("TRADE_LOSS", lossMsg);
                  SendTelegram("🔴 " + lossMsg);
                  if(InpMaxConscLosses > 0 && consecutiveLossCount >= InpMaxConscLosses)
                  {
                     dailyHaltActive = true;
                     string haltMsg = StringFormat("[CONSECUTIVE LOSS LIMIT] %d consecutive losses reached. Trading paused for today.", consecutiveLossCount);
                     LogAudit("CIRCUIT_BREAKER", haltMsg);
                     DispatchAlert(haltMsg);
                  }
               }
               else if(netProfit > 0.0)
               {
                  consecutiveLossCount = 0; // Reset consecutive loss counter on win
                  string winMsg = StringFormat("Deal #%d closed at PROFIT: +%.2f %s. Consecutive loss counter reset.",
                                               dealTicket, netProfit, accInfo.Currency());
                  LogAudit("TRADE_PROFIT", winMsg);
                  SendTelegram("🟢 " + winMsg);
               }
            }
         }
      }
   }
}

//+------------------------------------------------------------------+
//| EVALUATE SCALPING SIGNALS                                        |
//+------------------------------------------------------------------+
void EvaluateScalpSignals()
{
   double fastEMA[], medEMA[], trendEMA[], rsi[], atr[];
   ArraySetAsSeries(fastEMA, true);
   ArraySetAsSeries(medEMA, true);
   ArraySetAsSeries(trendEMA, true);
   ArraySetAsSeries(rsi, true);
   ArraySetAsSeries(atr, true);

   // Copy 4 bars of RSI to validate prior pullback condition
   if(CopyBuffer(handleFastEMA, 0, 1, 2, fastEMA) < 2 ||
      CopyBuffer(handleMedEMA, 0, 1, 2, medEMA) < 2 ||
      CopyBuffer(handleTrendEMA, 0, 1, 2, trendEMA) < 2 ||
      CopyBuffer(handleRSI, 0, 1, 4, rsi) < 4 ||
      CopyBuffer(handleATR, 0, 1, 2, atr) < 2)
   {
      return;
   }

   // ADX Filter Check
   if(InpUseADXFilter)
   {
      double adxVal[1];
      if(CopyBuffer(handleADX, 0, 1, 1, adxVal) >= 1)
      {
         if(adxVal[0] < InpMinADXLevel) return; // Market is in dead sideways chop
      }
   }

   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   if(CopyRates(_Symbol, _Period, 1, 2, rates) < 2) return;

   double close1 = rates[0].close;
   double open1  = rates[0].open;
   double currentATR = atr[0];
   if(currentATR <= 0) return;

   // Volatility Shock Guard
   if(InpUseShockFilter && ((rates[0].high - rates[0].low) > (currentATR * InpShockMultiplier)))
   {
      LogAudit("SHOCK_GUARD", StringFormat("Abnormal bar range: %.2f (%.1fx ATR). Entry blocked.", (rates[0].high - rates[0].low), InpShockMultiplier));
      return;
   }

   // ------------------- VALIDATED BUY SIGNAL -------------------
   bool trendBullish = InpStrictAlignment ? 
                       (close1 > fastEMA[0] && fastEMA[0] > medEMA[0] && medEMA[0] > trendEMA[0]) :
                       (close1 > trendEMA[0] && fastEMA[0] >= medEMA[0]);

   // Pullback Validation: RSI was recently in value zone (< InpRSIPullbackMin) and now crossed above InpRSIUpperLevel
   bool rsiHadPullbackBull = (rsi[1] <= InpRSIPullbackMin || rsi[2] <= InpRSIPullbackMin || rsi[3] <= InpRSIPullbackMin);
   bool rsiCrossBull       = (rsi[1] <= InpRSIUpperLevel && rsi[0] > InpRSIUpperLevel);
   bool candleBullish      = (close1 > open1 && close1 > fastEMA[0]);

   if(trendBullish && rsiHadPullbackBull && rsiCrossBull && candleBullish)
   {
      int buyCount = CountSameDirectionPositions(POSITION_TYPE_BUY);
      if(buyCount < InpMaxSameDirectionTrades)
      {
         DispatchOrder(ORDER_TYPE_BUY, currentATR);
         LogAudit("MULTI_ENTRY", StringFormat("Buy signal fired. Buy positions: %d/%d", buyCount + 1, InpMaxSameDirectionTrades));
      }
      else
      {
         LogAudit("MULTI_ENTRY", StringFormat("Buy signal blocked. Max buy positions reached: %d/%d", buyCount, InpMaxSameDirectionTrades));
      }
      return;
   }

   // ------------------- VALIDATED SELL SIGNAL -------------------
   bool trendBearish = InpStrictAlignment ? 
                       (close1 < fastEMA[0] && fastEMA[0] < medEMA[0] && medEMA[0] < trendEMA[0]) :
                       (close1 < trendEMA[0] && fastEMA[0] <= medEMA[0]);

   // Pullback Validation: RSI was recently in value zone (> InpRSIPullbackMax) and now crossed below InpRSILowerLevel
   bool rsiHadPullbackBear = (rsi[1] >= InpRSIPullbackMax || rsi[2] >= InpRSIPullbackMax || rsi[3] >= InpRSIPullbackMax);
   bool rsiCrossBear       = (rsi[1] >= InpRSILowerLevel && rsi[0] < InpRSILowerLevel);
   bool candleBearish      = (close1 < open1 && close1 < fastEMA[0]);

   if(trendBearish && rsiHadPullbackBear && rsiCrossBear && candleBearish)
   {
      int sellCount = CountSameDirectionPositions(POSITION_TYPE_SELL);
      if(sellCount < InpMaxSameDirectionTrades)
      {
         DispatchOrder(ORDER_TYPE_SELL, currentATR);
         LogAudit("MULTI_ENTRY", StringFormat("Sell signal fired. Sell positions: %d/%d", sellCount + 1, InpMaxSameDirectionTrades));
      }
      else
      {
         LogAudit("MULTI_ENTRY", StringFormat("Sell signal blocked. Max sell positions reached: %d/%d", sellCount, InpMaxSameDirectionTrades));
      }
      return;
   }
}

//+------------------------------------------------------------------+
//| EXECUTE ORDER WITH RETRY ENGINE & STOP-LEVEL COMPLIANCE          |
//+------------------------------------------------------------------+
void DispatchOrder(ENUM_ORDER_TYPE orderType, double currentATR)
{
   double ask = symInfo.Ask();
   double bid = symInfo.Bid();
   double executionPrice = (orderType == ORDER_TYPE_BUY) ? ask : bid;

   // 1. Broker minimum stop level compliance
   long stopsLevel  = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   long freezeLevel = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL);
   double minAllowedDistance = MathMax(stopsLevel, freezeLevel) * _Point;

   double slDistance = currentATR * InpATRMultiplierSL;
   double tpDistance = currentATR * InpATRMultiplierTP;

   if(slDistance < minAllowedDistance) slDistance = minAllowedDistance + (10 * _Point);
   if(tpDistance < minAllowedDistance) tpDistance = minAllowedDistance + (10 * _Point);

   double slPrice = (orderType == ORDER_TYPE_BUY) ? NormalizeDouble(executionPrice - slDistance, _Digits)
                                                  : NormalizeDouble(executionPrice + slDistance, _Digits);
   double tpPrice = (orderType == ORDER_TYPE_BUY) ? NormalizeDouble(executionPrice + tpDistance, _Digits)
                                                  : NormalizeDouble(executionPrice - tpDistance, _Digits);

   double slPoints = slDistance / _Point;
   double lotSize = CalculateLotSize(slPoints);

   if(lotSize <= 0.0)
   {
      LogAudit("ORDER_REJECT", "Risk percent resulted in 0.0 volume. Order refused.");
      return;
   }

   // 2. Retry loop (Up to 3 attempts with exponential backoff)
   for(int attempt = 1; attempt <= 3; attempt++)
   {
      ResetLastError();
      symInfo.RefreshRates();
      executionPrice = (orderType == ORDER_TYPE_BUY) ? symInfo.Ask() : symInfo.Bid();

      bool success = (orderType == ORDER_TYPE_BUY) ?
                     trade.Buy(lotSize, _Symbol, executionPrice, slPrice, tpPrice, InpTradeComment) :
                     trade.Sell(lotSize, _Symbol, executionPrice, slPrice, tpPrice, InpTradeComment);

      if(success)
      {
         dailyTradeCount++;
         ulong ticket = trade.ResultOrder();
         string notifyMsg = StringFormat("[ORDER EXECUTED] %s %.2f lots on %s @ %s (SL: %s, TP: %s)",
                                         EnumToString(orderType), lotSize, _Symbol,
                                         DoubleToString(executionPrice, _Digits),
                                         DoubleToString(slPrice, _Digits),
                                         DoubleToString(tpPrice, _Digits));
         LogAudit("TRADE_OPEN", notifyMsg);
         DispatchAlert(notifyMsg);
         return;
      }
      else
      {
         uint retcode = trade.ResultRetcode();
         int sysErr = GetLastError();
         PrintFormat("[EXECUTION ATTEMPT %d FAILED] Retcode: %d (%s), SysErr: %d", attempt, retcode, trade.ResultRetcodeDescription(), sysErr);

         if(retcode == TRADE_RETCODE_REQUOTE)
         {
            Sleep(50); // Minimal 50ms pause to refresh quotes without blocking terminal
            continue;
         }
         else
         {
            break; // Non-recoverable error
         }
      }
   }
}

//+------------------------------------------------------------------+
//| POSITION SIZING & VOLUME NORMALIZATION                           |
//+------------------------------------------------------------------+
double CalculateLotSize(double slPoints)
{
   if(InpLotMode == LOT_MODE_FIXED)
   {
      return NormalizeVolume(InpFixedLotSize);
   }

   if(InpLotMode == LOT_MODE_ADAPTIVE)
   {
      double adaptiveLot = 0.1;
      if(InpUseADXFilter && handleADX != INVALID_HANDLE)
      {
         double adxBuf[1];
         if(CopyBuffer(handleADX, 0, 1, 1, adxBuf) >= 1)
         {
            if(adxBuf[0] >= 32.0)      adaptiveLot = 0.3;
            else if(adxBuf[0] >= 26.0) adaptiveLot = 0.2;
         }
      }
      return NormalizeVolume(adaptiveLot);
   }

   if(InpRiskPercent <= 0.0 || slPoints <= 0.0) return 0.0;

   double equity = accInfo.Equity();
   double riskAmount = equity * (InpRiskPercent / 100.0);

   double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);

   if(tickValue <= 0 || tickSize <= 0) return 0.0;

   double pointValuePerLot = (tickValue / tickSize) * _Point;
   if(pointValuePerLot <= 0) return 0.0;

   double rawLot = riskAmount / (slPoints * pointValuePerLot);
   return NormalizeVolume(rawLot);
}

double NormalizeVolume(double volume)
{
   double minLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double stepLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

   if(stepLot <= 0) stepLot = 0.01;

   // Floor to step size (Safety principle: risk is strictly <= configured %)
   double normalized = MathFloor(volume / stepLot) * stepLot;

   if(normalized < minLot) normalized = minLot;
   if(normalized > maxLot) normalized = maxLot;

   int stepDigits = (int)MathMax(0, -MathLog10(stepLot));
   return NormalizeDouble(normalized, stepDigits);
}

//+------------------------------------------------------------------+
//| INITIAL RISK DISTANCE TRACKER (Preserves true R after Breakeven) |
//+------------------------------------------------------------------+
double GetOrRegisterInitialRiskDist(ulong ticket, ENUM_POSITION_TYPE type, double openPrice, double currentSL, double pipPt)
{
   for(int i = 0; i < ArraySize(trackedRiskTickets); i++)
   {
      if(trackedRiskTickets[i] == ticket) return trackedRiskDistances[i];
   }

   double dist = 0.0;
   if(currentSL > 0.0)
   {
      bool slStillInitial = (type == POSITION_TYPE_BUY && currentSL < openPrice) ||
                            (type == POSITION_TYPE_SELL && currentSL > openPrice);
      if(slStillInitial)
         dist = MathAbs(openPrice - currentSL);
   }
   if(dist <= 0.0) dist = 100.0 * pipPt;

   int sz = ArraySize(trackedRiskTickets);
   ArrayResize(trackedRiskTickets, sz + 1);
   ArrayResize(trackedRiskDistances, sz + 1);
   trackedRiskTickets[sz]   = ticket;
   trackedRiskDistances[sz] = dist;
   return dist;
}

//+------------------------------------------------------------------+
//| POSITION MANAGEMENT: BREAKEVEN, TRAILING & PARTIAL SCALING       |
//+------------------------------------------------------------------+
void ManageActivePositions()
{
   double pipPt = PipPoint();
   long stopsLevel  = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   long freezeLevel = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL);
   double minStopDist = MathMax(stopsLevel, freezeLevel) * _Point;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!posInfo.SelectByIndex(i)) continue;
      if(posInfo.Symbol() != _Symbol || posInfo.Magic() != InpMagicNumber) continue;

      ulong  ticket       = posInfo.Ticket();
      double openPrice    = posInfo.PriceOpen();
      double currentSL    = posInfo.StopLoss();
      double currentTP    = posInfo.TakeProfit();
      double currentPrice = posInfo.PriceCurrent();
      double positionVol  = posInfo.Volume();
      datetime openTime   = (datetime)PositionGetInteger(POSITION_TIME);
      ENUM_POSITION_TYPE type = posInfo.PositionType();

      double initialRiskDist = GetOrRegisterInitialRiskDist(ticket, type, openPrice, currentSL, pipPt);

      // 1. Time-Based Stale Trade Exit
      if(InpMaxTradeBars > 0)
      {
         int barsHeld = iBarShift(_Symbol, _Period, openTime);
         if(barsHeld >= InpMaxTradeBars)
         {
            trade.PositionClose(ticket);
            LogAudit("TIME_EXIT", StringFormat("Position #%d closed after %d bars elapsed.", ticket, barsHeld));
            continue;
         }
      }

      // 2. Partial Profit Taking (Scale out 50% at +1.5R)
      if(InpUsePartialClose && !IsTicketPartiallyClosed(ticket))
      {
         double partialTargetDist = initialRiskDist * InpPartialCloseR;
         bool inProfitForPartial = (type == POSITION_TYPE_BUY) ? 
                                   ((currentPrice - openPrice) >= partialTargetDist) :
                                   ((openPrice - currentPrice) >= partialTargetDist);

         if(inProfitForPartial && positionVol >= (SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN) * 2.0))
         {
            double closeVol = NormalizeVolume(positionVol * 0.5);
            if(trade.PositionClosePartial(ticket, closeVol))
            {
               RegisterPartialClose(ticket);
               LogAudit("PARTIAL_CLOSE", StringFormat("Scaled out 50%% (%.2f lots) on #%d", closeVol, ticket));
            }
         }
      }

      // 3. Breakeven Migration
      if(InpUseBreakeven)
      {
         double beTriggerDist = initialRiskDist * InpBreakevenTriggerR;

         if(type == POSITION_TYPE_BUY)
         {
            if((currentPrice - openPrice) >= beTriggerDist && currentSL < openPrice)
            {
               double newSL = NormalizeDouble(openPrice + (InpBreakevenLockPts * pipPt), _Digits);
               if((currentPrice - newSL) > minStopDist && newSL > currentSL)
               {
                  ResetLastError();
                  if(trade.PositionModify(ticket, newSL, currentTP))
                  {
                     LogAudit("BREAKEVEN", StringFormat("Buy #%d SL secured to %s", ticket, DoubleToString(newSL, _Digits)));
                  }
                  else
                  {
                     PrintFormat("[BE FAIL #%d] Code: %d, SysErr: %d", ticket, trade.ResultRetcode(), GetLastError());
                  }
               }
            }
         }
         else if(type == POSITION_TYPE_SELL)
         {
            if((openPrice - currentPrice) >= beTriggerDist && (currentSL > openPrice || currentSL == 0))
            {
               double newSL = NormalizeDouble(openPrice - (InpBreakevenLockPts * pipPt), _Digits);
               if((newSL - currentPrice) > minStopDist && (currentSL == 0 || newSL < currentSL))
               {
                  ResetLastError();
                  if(trade.PositionModify(ticket, newSL, currentTP))
                  {
                     LogAudit("BREAKEVEN", StringFormat("Sell #%d SL secured to %s", ticket, DoubleToString(newSL, _Digits)));
                  }
                  else
                  {
                     PrintFormat("[BE FAIL #%d] Code: %d, SysErr: %d", ticket, trade.ResultRetcode(), GetLastError());
                  }
               }
            }
         }
      }

      // 4. Trailing Stop Execution
      if(InpUseTrailingStop)
      {
         double trailStartDist = initialRiskDist * InpTrailingStartR;
         double trailStepDist  = MathMax(InpTrailingStepPts * pipPt, minStopDist + (2.0 * pipPt));
         double minTrailDelta  = 0.5 * pipPt;

         if(type == POSITION_TYPE_BUY)
         {
            if((currentPrice - openPrice) >= trailStartDist)
            {
               double candidateSL = NormalizeDouble(currentPrice - trailStepDist, _Digits);
               if(candidateSL > currentSL + minTrailDelta && (currentPrice - candidateSL) > minStopDist)
               {
                  ResetLastError();
                  if(trade.PositionModify(ticket, candidateSL, currentTP))
                  {
                     LogAudit("TRAILING_STOP", StringFormat("Buy #%d SL trailed to %s", ticket, DoubleToString(candidateSL, _Digits)));
                  }
                  else
                  {
                     PrintFormat("[TRAILING FAIL #%d] Code: %d, SysErr: %d", ticket, trade.ResultRetcode(), GetLastError());
                  }
               }
            }
         }
         else if(type == POSITION_TYPE_SELL)
         {
            if((openPrice - currentPrice) >= trailStartDist)
            {
               double candidateSL = NormalizeDouble(currentPrice + trailStepDist, _Digits);
               if((currentSL == 0 || candidateSL < currentSL - minTrailDelta) && (candidateSL - currentPrice) > minStopDist)
               {
                  ResetLastError();
                  if(trade.PositionModify(ticket, candidateSL, currentTP))
                  {
                     LogAudit("TRAILING_STOP", StringFormat("Sell #%d SL trailed to %s", ticket, DoubleToString(candidateSL, _Digits)));
                  }
                  else
                  {
                     PrintFormat("[TRAILING FAIL #%d] Code: %d, SysErr: %d", ticket, trade.ResultRetcode(), GetLastError());
                  }
               }
            }
         }
      }
   }
}

//+------------------------------------------------------------------+
//| COUNT CONCURRENT POSITIONS                                       |
//+------------------------------------------------------------------+
int CountBotPositions()
{
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!posInfo.SelectByIndex(i)) continue;
      if(posInfo.Symbol() == _Symbol && posInfo.Magic() == InpMagicNumber) count++;
   }
   return count;
}

//+------------------------------------------------------------------+
//| COUNT POSITIONS BY DIRECTION                                     |
//+------------------------------------------------------------------+
int CountSameDirectionPositions(ENUM_POSITION_TYPE type)
{
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!posInfo.SelectByIndex(i)) continue;
      if(posInfo.Symbol() != _Symbol || posInfo.Magic() != InpMagicNumber) continue;
      if(posInfo.PositionType() == type) count++;
   }
   return count;
}

//+------------------------------------------------------------------+
//| BASKET PROFIT EXIT (Close all positions at combined target)      |
//+------------------------------------------------------------------+
void ManageBasketExit()
{
   if(!InpUseBasketExit) return;

   double totalProfit = 0.0;
   int posCount = 0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!posInfo.SelectByIndex(i)) continue;
      if(posInfo.Symbol() != _Symbol || posInfo.Magic() != InpMagicNumber) continue;

      totalProfit += posInfo.Profit() + posInfo.Swap() + posInfo.Commission();
      posCount++;
   }

   if(posCount == 0) return;

   double basketTarget = InpBasketTargetUSD;

   // If R-based target is set, use average risk instead
   if(InpBasketTargetR > 0.0)
   {
      double totalRiskUSD = 0.0;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         if(!posInfo.SelectByIndex(i)) continue;
         if(posInfo.Symbol() != _Symbol || posInfo.Magic() != InpMagicNumber) continue;
         double slDist = MathAbs(posInfo.PriceOpen() - posInfo.StopLoss()) / _Point;
         double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
         double tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
         if(tickSize > 0 && tickValue > 0)
         {
            double pointValuePerLot = (tickValue / tickSize) * _Point;
            totalRiskUSD += slDist * pointValuePerLot * posInfo.Volume();
         }
      }
      if(totalRiskUSD > 0) basketTarget = totalRiskUSD * InpBasketTargetR;
   }

   if(totalProfit >= basketTarget)
   {
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         if(!posInfo.SelectByIndex(i)) continue;
         if(posInfo.Symbol() != _Symbol || posInfo.Magic() != InpMagicNumber) continue;

         if(trade.PositionClose(posInfo.Ticket()))
         {
            LogAudit("BASKET_CLOSE", StringFormat("Closed #%d at basket profit $%.2f", posInfo.Ticket(), totalProfit));
         }
      }
      ArrayResize(partiallyClosedTickets, 0);
      ArrayResize(trackedRiskTickets, 0);
      ArrayResize(trackedRiskDistances, 0);
      string msg = StringFormat("[BASKET EXIT] Closed %d positions at combined profit $%.2f", posCount, totalProfit);
      LogAudit("BASKET_EXIT", msg);
      DispatchAlert(msg);
   }
}

//+------------------------------------------------------------------+
//| EMERGENCY HARD EQUITY STOP                                       |
//+------------------------------------------------------------------+
bool CheckHardEquityTrip(double currentEquity)
{
   if(InpHardEquityStopPct <= 0.0 || hardEquityTripActive || sessionPeakEquity <= 0.0 || currentEquity <= 0.0)
      return hardEquityTripActive;

   double maxPermittedLoss = sessionPeakEquity * (InpHardEquityStopPct / 100.0);
   if((sessionPeakEquity - currentEquity) >= maxPermittedLoss)
   {
      hardEquityTripActive = true;
      dailyHaltActive = true;

      // Emergency liquidation of all bot positions
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         if(!posInfo.SelectByIndex(i)) continue;
         if(posInfo.Symbol() == _Symbol && posInfo.Magic() == InpMagicNumber)
         {
            trade.PositionClose(posInfo.Ticket());
         }
      }

      string alertMsg = StringFormat("[HARD EQUITY TRIP] Max account drawdown of %.1f%% breached. Liquidated all trades.", InpHardEquityStopPct);
      LogAudit("EMERGENCY_HALT", alertMsg);
      DispatchAlert(alertMsg);
      return true;
   }
   return false;
}

//+------------------------------------------------------------------+
//| CIRCUIT BREAKER & DAILY ROLLOVER                                 |
//+------------------------------------------------------------------+
void CheckDailyRolloverReset()
{
   MqlDateTime dt;
   TimeCurrent(dt);

   if(dt.day != currentDayTracked)
   {
      currentDayTracked    = dt.day;
      dailyStartEquity     = accInfo.Equity();
      sessionPeakEquity    = dailyStartEquity; // Reset session high watermark
      dailyTradeCount      = 0;
      consecutiveLossCount = 0;                // Reset consecutive loss streak
      dailyHaltActive      = false;
      hardEquityTripActive = false;            // Reset emergency equity halt for new trading day
      circuitAlertLogged   = false;
      ArrayResize(partiallyClosedTickets, 0);
      ArrayResize(trackedRiskTickets, 0);
      ArrayResize(trackedRiskDistances, 0);

      LogAudit("DAILY_RESET", StringFormat("New day registered. Baseline Equity reset to: %.2f", dailyStartEquity));
   }
}

bool IsDailyDrawdownExceeded(double currentEquity)
{
   if(InpDailyMaxLossPct <= 0.0 || dailyHaltActive || dailyStartEquity <= 0.0 || currentEquity <= 0.0)
      return dailyHaltActive;

   double drawdown = dailyStartEquity - currentEquity;
   if(drawdown > 0)
   {
      double drawdownPct = (drawdown / dailyStartEquity) * 100.0;
      if(drawdownPct >= InpDailyMaxLossPct)
      {
         dailyHaltActive = true;
         if(!circuitAlertLogged)
         {
            string msg = StringFormat("[CIRCUIT BREAKER HIT] Daily loss reached %.2f%% (Limit: %.2f%%). Trading halted for today.",
                                      drawdownPct, InpDailyMaxLossPct);
            LogAudit("CIRCUIT_BREAKER", msg);
            DispatchAlert(msg);
            circuitAlertLogged = true;
         }
         return true;
      }
   }
   return false;
}

//+------------------------------------------------------------------+
//| TIME & SESSION MANAGEMENT (GMT SYNCHRONIZED)                     |
//+------------------------------------------------------------------+
bool IsTradingSessionValid()
{
   if(!InpUseTimeFilter) return true;

   MqlDateTime dt;
   TimeGMT(dt);

   // Weekend check
   if(dt.day_of_week == 0 || dt.day_of_week == 6) return false;

   // Friday late close protection (Avoid weekend gap risk after 19:30 GMT)
   if(dt.day_of_week == 5 && dt.hour >= 19 && dt.min >= 30) return false;

   // Broker rollover spread spike avoidance
   if(InpAvoidRollover)
   {
      if((dt.hour == 21 && dt.min >= 50) || dt.hour == 22 || (dt.hour == 23 && dt.min <= 10))
      {
         return false;
      }
   }

   // Trading hours window
   if(dt.hour < InpStartHourGMT || dt.hour >= InpEndHourGMT) return false;

   return true;
}

//+------------------------------------------------------------------+
//| THROTTLED MT5 ECONOMIC CALENDAR API (CALLED AT MOST ONCE / 60 SEC)|
//+------------------------------------------------------------------+
bool IsHighImpactNewsActive()
{
   if(!InpUseNewsFilter) return false;

   uint nowMs = GetTickCount();
   if(nowMs - lastCalendarCheckMs < 60000) // 60-second cache
   {
      return cachedNewsBlocked;
   }

   lastCalendarCheckMs = nowMs;
   datetime now = TimeCurrent();
   datetime startTime = now - (InpNewsAfterMinutes * 60);
   datetime endTime   = now + (InpNewsBeforeMinutes * 60);

   MqlCalendarValue values[];
   int count = CalendarValueHistory(values, startTime, endTime, "US");

   if(count < 0)
   {
      // Calendar API error or unsupported by broker
      cachedNewsBlocked = false;
      return false;
   }

   for(int i = 0; i < count; i++)
   {
      MqlCalendarEvent event;
      if(CalendarEventById(values[i].event_id, event))
      {
         if(event.importance == CALENDAR_IMPORTANCE_HIGH)
         {
            cachedNewsBlocked  = true;
            cachedNewsHeadline = event.name;
            return true;
         }
      }
   }

   cachedNewsBlocked  = false;
   cachedNewsHeadline = "None";
   return false;
}

//+------------------------------------------------------------------+
//| BROKER FILLING MODE CONFIGURATOR                                 |
//+------------------------------------------------------------------+
void ConfigureFillingMode()
{
   uint filling = (uint)SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
   if((filling & SYMBOL_FILLING_FOK) != 0)
      trade.SetTypeFilling(ORDER_FILLING_FOK);
   else if((filling & SYMBOL_FILLING_IOC) != 0)
      trade.SetTypeFilling(ORDER_FILLING_IOC);
   else
      trade.SetTypeFilling(ORDER_FILLING_RETURN);
}

//+------------------------------------------------------------------+
//| PARTIAL CLOSE REGISTRATION TRACKER                               |
//+------------------------------------------------------------------+
bool IsTicketPartiallyClosed(ulong ticket)
{
   for(int i = 0; i < ArraySize(partiallyClosedTickets); i++)
   {
      if(partiallyClosedTickets[i] == ticket) return true;
   }
   return false;
}

void RegisterPartialClose(ulong ticket)
{
   int sz = ArraySize(partiallyClosedTickets);
   ArrayResize(partiallyClosedTickets, sz + 1);
   partiallyClosedTickets[sz] = ticket;
}

//+------------------------------------------------------------------+
//| ON-CHART HUD DASHBOARD (LOW-CPU IMPLEMENTATION)                  |
//+------------------------------------------------------------------+
void CreateLabel(string name, string text, int x, int y, color clr, int fontSize = 9, bool isBold = false)
{
   if(ObjectFind(0, name) < 0)
   {
      ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
      ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
      ObjectSetString(0, name, OBJPROP_FONT, isBold ? "Segoe UI Bold" : "Segoe UI");
      ObjectSetInteger(0, name, OBJPROP_FONTSIZE, fontSize);
   }
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
}

void CreateDashboard()
{
   string bgName = "XAUUSD_HUD_BG";
   if(ObjectFind(0, bgName) < 0)
   {
      ObjectCreate(0, bgName, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, bgName, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, bgName, OBJPROP_XDISTANCE, InpDashboardX);
      ObjectSetInteger(0, bgName, OBJPROP_YDISTANCE, InpDashboardY);
      ObjectSetInteger(0, bgName, OBJPROP_XSIZE, 320);
      ObjectSetInteger(0, bgName, OBJPROP_YSIZE, 265); // Taller for multi-trade info
      ObjectSetInteger(0, bgName, OBJPROP_BGCOLOR, CLR_PANEL_BG);
      ObjectSetInteger(0, bgName, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, bgName, OBJPROP_COLOR, CLR_PANEL_BORDER);
      ObjectSetInteger(0, bgName, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, bgName, OBJPROP_HIDDEN, true);
   }

   int startX = InpDashboardX + 14;
   int startY = InpDashboardY + 12;

   CreateLabel("XAUUSD_HUD_TITLE", "⚜ XAUUSD SCALPER PRO", startX, startY, CLR_ACCENT_GOLD, 10, true);
   CreateLabel("XAUUSD_HUD_SUB", "v2.11 | M5", startX + 225, startY + 2, CLR_NEUTRAL_SLV, 8, false);
   CreateLabel("XAUUSD_HUD_SEP", "───────────────────────────────────", startX, startY + 16, CLR_PANEL_BORDER, 8, false);

   CreateLabel("XAUUSD_HUD_L1", "Trend (200 EMA):", startX, startY + 34, CLR_MUTED_GRAY, 9, false);
   CreateLabel("XAUUSD_HUD_V1", "Calculating...", startX + 130, startY + 34, CLR_TEXT_WHITE, 9, true);

   CreateLabel("XAUUSD_HUD_L2", "Current Spread:", startX, startY + 54, CLR_MUTED_GRAY, 9, false);
   CreateLabel("XAUUSD_HUD_V2", "0 pts", startX + 130, startY + 54, CLR_TEXT_WHITE, 9, true);

   CreateLabel("XAUUSD_HUD_L3", "News Shield:", startX, startY + 74, CLR_MUTED_GRAY, 9, false);
   CreateLabel("XAUUSD_HUD_V3", "Scanning...", startX + 130, startY + 74, CLR_TEXT_WHITE, 9, true);

   CreateLabel("XAUUSD_HUD_L4", "Market Regime:", startX, startY + 94, CLR_MUTED_GRAY, 9, false);
   CreateLabel("XAUUSD_HUD_V4", "Active", startX + 130, startY + 94, CLR_TEXT_WHITE, 9, true);

   CreateLabel("XAUUSD_HUD_L5", "Daily P&L:", startX, startY + 114, CLR_MUTED_GRAY, 9, false);
   CreateLabel("XAUUSD_HUD_V5", "$0.00 (0.00%)", startX + 130, startY + 114, CLR_TEXT_WHITE, 9, true);

   CreateLabel("XAUUSD_HUD_L6", "Daily Trades:", startX, startY + 134, CLR_MUTED_GRAY, 9, false);
   CreateLabel("XAUUSD_HUD_V6", "0 / 15", startX + 130, startY + 134, CLR_TEXT_WHITE, 9, true);

   CreateLabel("XAUUSD_HUD_L7", "Buy Positions:", startX, startY + 154, CLR_MUTED_GRAY, 9, false);
   CreateLabel("XAUUSD_HUD_V7", "0 / 3", startX + 130, startY + 154, CLR_TEXT_WHITE, 9, true);

   CreateLabel("XAUUSD_HUD_L8", "Sell Positions:", startX, startY + 174, CLR_MUTED_GRAY, 9, false);
   CreateLabel("XAUUSD_HUD_V8", "0 / 3", startX + 130, startY + 174, CLR_TEXT_WHITE, 9, true);

   CreateLabel("XAUUSD_HUD_L9", "Basket Target:", startX, startY + 194, CLR_MUTED_GRAY, 9, false);
   CreateLabel("XAUUSD_HUD_V9", "$0.00", startX + 130, startY + 194, CLR_TEXT_WHITE, 9, true);

   CreateLabel("XAUUSD_HUD_SEP2", "───────────────────────────────────", startX, startY + 214, CLR_PANEL_BORDER, 8, false);
   CreateLabel("XAUUSD_HUD_STATUS", "Status: Monitoring Session", startX, startY + 230, CLR_STATUS_AQUA, 8, false);

   ChartRedraw(0);
}

void DestroyDashboard()
{
   ObjectsDeleteAll(0, "XAUUSD_HUD_");
   ChartRedraw(0);
}

void UpdateDashboard(bool forceRedraw)
{
   if(!InpShowDashboard) return;

   // 1. Trend Direction
   double trendBuffer[1];
   string trendStr = "NEUTRAL";
   color trendColor = CLR_MUTED_GRAY;
   if(CopyBuffer(handleTrendEMA, 0, 1, 1, trendBuffer) == 1)
   {
      double lastClose = iClose(_Symbol, _Period, 1);
      if(lastClose > trendBuffer[0])
      {
         trendStr = "BULLISH ▲";
         trendColor = CLR_STATUS_LIME;
      }
      else
      {
         trendStr = "BEARISH ▼";
         trendColor = CLR_STATUS_TOMATO;
      }
   }
   ObjectSetString(0, "XAUUSD_HUD_V1", OBJPROP_TEXT, trendStr);
   ObjectSetInteger(0, "XAUUSD_HUD_V1", OBJPROP_COLOR, trendColor);

   // 2. Spread (pip-pts normalized across 2-digit & 3-digit Gold)
   double spreadUSD = symInfo.Ask() - symInfo.Bid();
   double spreadPts = spreadUSD / PipPoint();
   string spreadStr = StringFormat("%.1f pts ($%.2f) %s", spreadPts, spreadUSD, (spreadPts <= InpMaxSpreadPoints ? "[OK]" : "[WIDE]"));
   color spreadColor = (spreadPts <= InpMaxSpreadPoints) ? CLR_STATUS_LIME : CLR_STATUS_TOMATO;
   ObjectSetString(0, "XAUUSD_HUD_V2", OBJPROP_TEXT, spreadStr);
   ObjectSetInteger(0, "XAUUSD_HUD_V2", OBJPROP_COLOR, spreadColor);

   // 3. News Status
   string newsStr = cachedNewsBlocked ? StringFormat("PAUSED (%s)", cachedNewsHeadline) : "ACTIVE (Safe)";
   color newsColor = cachedNewsBlocked ? CLR_STATUS_WARN : CLR_STATUS_AQUA;
   ObjectSetString(0, "XAUUSD_HUD_V3", OBJPROP_TEXT, newsStr);
   ObjectSetInteger(0, "XAUUSD_HUD_V3", OBJPROP_COLOR, newsColor);

   // 4. Volatility / ADX Regime
   string regimeStr = "Normal Vol";
   double latestADX = 100.0;
   if(InpUseADXFilter)
   {
      double adxBuf[1];
      if(CopyBuffer(handleADX, 0, 1, 1, adxBuf) == 1)
      {
         latestADX = adxBuf[0];
         regimeStr = (latestADX >= InpMinADXLevel) ? StringFormat("Trending (%.1f)", latestADX) : StringFormat("Chop %.1f (Wait)", latestADX);
      }
   }
   ObjectSetString(0, "XAUUSD_HUD_V4", OBJPROP_TEXT, regimeStr);

   // 5. Daily P&L
   double currentEquity = accInfo.Equity();
   double dailyPL = (dailyStartEquity > 0) ? (currentEquity - dailyStartEquity) : 0.0;
   double dailyPLPct = (dailyStartEquity > 0) ? (dailyPL / dailyStartEquity) * 100.0 : 0.0;
   string plStr = StringFormat("%s$%.2f (%.2f%%)", (dailyPL >= 0 ? "+" : ""), dailyPL, dailyPLPct);
   color plColor = (dailyPL >= 0) ? CLR_STATUS_LIME : CLR_STATUS_TOMATO;
   ObjectSetString(0, "XAUUSD_HUD_V5", OBJPROP_TEXT, plStr);
   ObjectSetInteger(0, "XAUUSD_HUD_V5", OBJPROP_COLOR, plColor);

   // 6. Daily Trades
   ObjectSetString(0, "XAUUSD_HUD_V6", OBJPROP_TEXT, StringFormat("%d / %d", dailyTradeCount, InpMaxDailyTrades));

   // 7. Buy Positions
   int buyCount = CountSameDirectionPositions(POSITION_TYPE_BUY);
   ObjectSetString(0, "XAUUSD_HUD_V7", OBJPROP_TEXT, StringFormat("%d / %d", buyCount, InpMaxSameDirectionTrades));
   color buyColor = (buyCount >= InpMaxSameDirectionTrades) ? CLR_STATUS_TOMATO : CLR_TEXT_WHITE;
   ObjectSetInteger(0, "XAUUSD_HUD_V7", OBJPROP_COLOR, buyColor);

   // 8. Sell Positions
   int sellCount = CountSameDirectionPositions(POSITION_TYPE_SELL);
   ObjectSetString(0, "XAUUSD_HUD_V8", OBJPROP_TEXT, StringFormat("%d / %d", sellCount, InpMaxSameDirectionTrades));
   color sellColor = (sellCount >= InpMaxSameDirectionTrades) ? CLR_STATUS_TOMATO : CLR_TEXT_WHITE;
   ObjectSetInteger(0, "XAUUSD_HUD_V8", OBJPROP_COLOR, sellColor);

   // 9. Basket Progress
   double basketCurrent = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!posInfo.SelectByIndex(i)) continue;
      if(posInfo.Symbol() != _Symbol || posInfo.Magic() != InpMagicNumber) continue;
      basketCurrent += posInfo.Profit() + posInfo.Swap() + posInfo.Commission();
   }
   string basketStr = StringFormat("$%.2f / $%.2f", basketCurrent, InpBasketTargetUSD);
   color basketColor = (InpUseBasketExit && basketCurrent >= InpBasketTargetUSD) ? CLR_STATUS_LIME : CLR_TEXT_WHITE;
   ObjectSetString(0, "XAUUSD_HUD_V9", OBJPROP_TEXT, basketStr);
   ObjectSetInteger(0, "XAUUSD_HUD_V9", OBJPROP_COLOR, basketColor);

   // 10. Live Bot Status Footer
   string statusText = "Status: Scanning M5 Signals";
   color  statusClr  = CLR_STATUS_LIME;
   if(hardEquityTripActive)
   {
      statusText = "Status: HALTED (Hard Equity Stop)";
      statusClr  = CLR_STATUS_TOMATO;
   }
   else if(dailyHaltActive)
   {
      statusText = "Status: HALTED (Breaker / /stop)";
      statusClr  = CLR_STATUS_TOMATO;
   }
   else if(InpMaxDailyTrades > 0 && dailyTradeCount >= InpMaxDailyTrades)
   {
      statusText = "Status: Max Daily Trades Reached";
      statusClr  = CLR_STATUS_WARN;
   }
   else if(CountBotPositions() >= InpMaxOpenTrades)
   {
      statusText = "Status: Max Concurrent Positions";
      statusClr  = CLR_STATUS_AQUA;
   }
   else if(!IsTradingSessionValid())
   {
      statusText = "Status: Outside Session / Rollover";
      statusClr  = CLR_STATUS_WARN;
   }
   else if(cachedNewsBlocked)
   {
      statusText = "Status: Paused (High-Impact News)";
      statusClr  = CLR_STATUS_WARN;
   }
   else if(spreadPts > InpMaxSpreadPoints)
   {
      statusText = "Status: Blocked (Spread Too Wide)";
      statusClr  = CLR_STATUS_TOMATO;
   }
   else if(InpUseADXFilter && latestADX < InpMinADXLevel)
   {
      statusText = "Status: Waiting (Low ADX Chop)";
      statusClr  = CLR_STATUS_AQUA;
   }
   ObjectSetString(0, "XAUUSD_HUD_STATUS", OBJPROP_TEXT, statusText);
   ObjectSetInteger(0, "XAUUSD_HUD_STATUS", OBJPROP_COLOR, statusClr);

   if(forceRedraw) ChartRedraw(0);
}

//+------------------------------------------------------------------+
//| TELEGRAM HELPER (UTF-8 Safe URL Encoding)                        |
//+------------------------------------------------------------------+
string UrlEncode(const string raw)
{
   uchar utf8[];
   int len = StringToCharArray(raw, utf8, 0, WHOLE_ARRAY, CP_UTF8);
   string encoded = "";
   for(int i = 0; i < len; i++)
   {
      uchar c = utf8[i];
      if(c == 0) break;
      if((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
         (c >= '0' && c <= '9') || c == '-' || c == '_' || c == '.' || c == '~')
      {
         encoded += CharToString(c);
      }
      else if(c == ' ')
      {
         encoded += "+";
      }
      else
      {
         encoded += StringFormat("%%%02X", c);
      }
   }
   return encoded;
}

bool SendTelegram(const string text)
{
   if(InpTelegramBotToken == "" || InpTelegramChatID == 0) return false;

   string url = "https://api.telegram.org/bot" + InpTelegramBotToken +
                "/sendMessage?chat_id=" + IntegerToString(InpTelegramChatID) +
                "&text=" + UrlEncode(text);

   char   postData[];
   char   resultData[];
   string resultHeaders;
   int    timeout = 5000;

   ResetLastError();
   int res = WebRequest("GET", url, "", "", timeout, postData, 0, resultData, resultHeaders);
   if(res != 200)
   {
      PrintFormat("[TELEGRAM ERROR] HTTP %d, SysErr: %d - Response: %s", res, GetLastError(), CharArrayToString(resultData, 0, WHOLE_ARRAY, CP_UTF8));
      return false;
   }
   return true;
}

//+------------------------------------------------------------------+
//| NOTIFICATIONS & PERSISTENT AUDIT LOGGING                         |
//+------------------------------------------------------------------+
void DispatchAlert(string message)
{
   if(InpSendTerminalAlert) Alert(message);
   if(InpSendPushAlerts)    SendNotification(message);
   SendTelegram(message);
}

void LogAudit(string eventType, string details)
{
   PrintFormat("[%s] %s", eventType, details);

   if(!InpEnableFileLogging) return;

   int fileHandle = FileOpen("XAUUSD_Scalper_Audit.csv", FILE_READ|FILE_WRITE|FILE_CSV|FILE_ANSI, ',');
   if(fileHandle != INVALID_HANDLE)
   {
      FileSeek(fileHandle, 0, SEEK_END);
      FileWrite(fileHandle, TimeToString(TimeCurrent(), TIME_DATE|TIME_SECONDS), _Symbol, eventType, details);
      FileClose(fileHandle);
   }
}
//+------------------------------------------------------------------+