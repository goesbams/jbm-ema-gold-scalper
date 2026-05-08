//+------------------------------------------------------------------+
//|  JBM EMA Gold Scalper                                            |
//|  XAUUSD M1 Scalping EA — EMA Ribbon 8/13/21/34                  |
//|  Target: IC Markets Prop Firm                                    |
//|  Author: goesbams / JBM Trading                                  |
//+------------------------------------------------------------------+
#property copyright "JBM Trading"
#property version   "1.10"
#property strict

//--- Input Parameters
//--- EMA RIBBON
input group "=== EMA RIBBON ==="
input int EMA_Fast  = 8;
input int EMA_Mid1  = 13;
input int EMA_Mid2  = 21;
input int EMA_Slow  = 34;

//--- RISK MANAGEMENT
input group "=== RISK MANAGEMENT ==="
input double RiskPercent  = 0.5;   // % equity per trade
input double DailyDDLimit = 4.5;   // % daily drawdown limit (buffer dari 5%)
input double MaxDDLimit   = 9.0;   // % total drawdown limit (buffer dari 10%)

//--- ATR BASED SL/TP
input group "=== SL / TP / TRAILING ==="
input int    ATR_Period   = 14;
input double ATR_SL_Multi = 1.5;   // SL = 1.5x ATR
input double ATR_TP_Multi = 2.5;   // TP = 2.5x ATR  →  R:R = 1:1.67
input double TrailStart   = 1.0;   // mulai trailing setelah 1x ATR profit
input double TrailStep    = 0.5;   // trailing step 0.5x ATR

//--- RSI FILTER
input group "=== RSI FILTER ==="
input int RSI_Period = 14;
input int RSI_OB     = 65;   // overbought — skip buy di atas ini
input int RSI_OS     = 35;   // oversold   — skip sell di bawah ini

//--- SESSION FILTER (GMT)
input group "=== SESSION FILTER (GMT) ==="
input bool UseAsian  = false;  // Asian    00:00–08:00 GMT (choppy, spread lebar)
input bool UseLondon = true;   // London   08:00–12:00 GMT
input bool UseNY     = true;   // New York 13:00–17:00 GMT

//--- RIBBON QUALITY FILTER
input group "=== RIBBON QUALITY FILTER ==="
input double MaxRibbonWidth = 100.0; // skip entry saat ribbon terlalu lebar (momentum habis)
                                      // Data 2025: wide ribbon WR 25% vs narrow 75%

//--- SPREAD FILTER
input group "=== SPREAD FILTER ==="
input int MaxSpreadPts = 30;   // 30 pts = 0.30 pip (IC Markets XAUUSD normal)

//--- MAGIC NUMBER
input int MagicNumber = 20250508;

//--- Indicator handles
int handleEMA8, handleEMA13, handleEMA21, handleEMA34;
int handleATR, handleRSI;

//--- Daily drawdown tracking
double dayStartBalance;
datetime lastDayChecked;
bool tradingHaltedToday = false;

//+------------------------------------------------------------------+
//| Expert initialization                                            |
//+------------------------------------------------------------------+
int OnInit()
{
   handleEMA8  = iMA(_Symbol, PERIOD_M1, EMA_Fast,  0, MODE_EMA, PRICE_CLOSE);
   handleEMA13 = iMA(_Symbol, PERIOD_M1, EMA_Mid1,  0, MODE_EMA, PRICE_CLOSE);
   handleEMA21 = iMA(_Symbol, PERIOD_M1, EMA_Mid2,  0, MODE_EMA, PRICE_CLOSE);
   handleEMA34 = iMA(_Symbol, PERIOD_M1, EMA_Slow,  0, MODE_EMA, PRICE_CLOSE);
   handleATR   = iATR(_Symbol, PERIOD_M1, ATR_Period);
   handleRSI   = iRSI(_Symbol, PERIOD_M1, RSI_Period, PRICE_CLOSE);

   if(handleEMA8 == INVALID_HANDLE || handleEMA13 == INVALID_HANDLE ||
      handleEMA21 == INVALID_HANDLE || handleEMA34 == INVALID_HANDLE ||
      handleATR   == INVALID_HANDLE || handleRSI   == INVALID_HANDLE)
   {
      Print("ERROR: Failed to create indicator handles");
      return INIT_FAILED;
   }

   dayStartBalance  = AccountInfoDouble(ACCOUNT_BALANCE);
   lastDayChecked   = TimeCurrent();
   tradingHaltedToday = false;

   Print("JBM EMA Gold Scalper initialized. Balance: ", dayStartBalance);
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| Expert deinitialization                                          |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   IndicatorRelease(handleEMA8);
   IndicatorRelease(handleEMA13);
   IndicatorRelease(handleEMA21);
   IndicatorRelease(handleEMA34);
   IndicatorRelease(handleATR);
   IndicatorRelease(handleRSI);
}

//+------------------------------------------------------------------+
//| Main tick function                                               |
//+------------------------------------------------------------------+
void OnTick()
{
   //--- Reset daily tracking on new day
   ResetDailyTracking();

   //--- Check drawdown circuit breaker
   if(!CheckDrawdownLimits()) return;

   //--- Manage trailing stop on existing positions first
   ManageTrailingStop();

   //--- Only enter new trade on bar open (avoid repainting entries)
   if(!IsNewBar()) return;

   //--- Check session filter
   if(!IsSessionActive()) return;

   //--- Check spread filter
   if(!IsSpreadOK()) return;

   //--- No new trade if already have open position for this EA
   if(CountOpenPositions() > 0) return;

   //--- Get indicator values
   double ema8, ema13, ema21, ema34, atr, rsi;
   if(!GetIndicatorValues(ema8, ema13, ema21, ema34, atr, rsi)) return;

   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);

   //--- Ribbon width check (skip entry saat momentum sudah habis)
   double ribbonWidth = MathAbs(ema8 - ema34);
   if(ribbonWidth > MaxRibbonWidth) return;

   //--- BUY condition
   if(IsRibbonBullish(ema8, ema13, ema21, ema34) &&
      IsPriceRetrace(ask, ema8, ema13, true) &&
      rsi < RSI_OB)
   {
      double sl = ask - atr * ATR_SL_Multi;
      double tp = ask + atr * ATR_TP_Multi;
      double lots = CalcLotSize(ask - sl);
      OpenOrder(ORDER_TYPE_BUY, lots, ask, sl, tp);
   }

   //--- SELL condition
   else if(IsRibbonBearish(ema8, ema13, ema21, ema34) &&
           IsPriceRetrace(bid, ema8, ema13, false) &&
           rsi > RSI_OS)
   {
      double sl = bid + atr * ATR_SL_Multi;
      double tp = bid - atr * ATR_TP_Multi;
      double lots = CalcLotSize(sl - bid);
      OpenOrder(ORDER_TYPE_SELL, lots, bid, sl, tp);
   }
}

//+------------------------------------------------------------------+
//| Helper: Check and reset daily balance on new day                 |
//+------------------------------------------------------------------+
void ResetDailyTracking()
{
   MqlDateTime now, last;
   TimeToStruct(TimeCurrent(), now);
   TimeToStruct(lastDayChecked, last);

   if(now.day != last.day)
   {
      dayStartBalance    = AccountInfoDouble(ACCOUNT_BALANCE);
      lastDayChecked     = TimeCurrent();
      tradingHaltedToday = false;
      Print("New day — balance reset to: ", dayStartBalance);
   }
}

//+------------------------------------------------------------------+
//| Helper: Check daily DD and total DD limits                       |
//+------------------------------------------------------------------+
bool CheckDrawdownLimits()
{
   double equity   = AccountInfoDouble(ACCOUNT_EQUITY);
   double balance  = AccountInfoDouble(ACCOUNT_BALANCE);
   double initBal  = AccountInfoDouble(ACCOUNT_CREDIT) > 0
                     ? AccountInfoDouble(ACCOUNT_CREDIT)
                     : dayStartBalance;

   double dailyDD  = (dayStartBalance - equity) / dayStartBalance * 100.0;
   double totalDD  = (initBal - equity) / initBal * 100.0;

   if(dailyDD >= DailyDDLimit && !tradingHaltedToday)
   {
      Print("CIRCUIT BREAKER: Daily DD hit ", DoubleToString(dailyDD, 2),
            "% — closing all & halting today");
      CloseAllPositions();
      tradingHaltedToday = true;
   }

   if(totalDD >= MaxDDLimit)
   {
      Print("CIRCUIT BREAKER: Total DD hit ", DoubleToString(totalDD, 2),
            "% — closing all positions");
      CloseAllPositions();
      return false;
   }

   if(tradingHaltedToday) return false;
   return true;
}

//+------------------------------------------------------------------+
//| Helper: Session filter — London & NY only (GMT)                  |
//+------------------------------------------------------------------+
bool IsSessionActive()
{
   MqlDateTime t;
   TimeToStruct(TimeGMT(), t);
   int hour = t.hour;

   bool asian  = UseAsian  && (hour >= 0  && hour < 8);
   bool london = UseLondon && (hour >= 8  && hour < 12);
   bool ny     = UseNY     && (hour >= 13 && hour < 17);

   return (asian || london || ny);
}

//+------------------------------------------------------------------+
//| Helper: Spread filter                                            |
//+------------------------------------------------------------------+
bool IsSpreadOK()
{
   long spread = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
   return (spread <= MaxSpreadPts);
}

//+------------------------------------------------------------------+
//| Helper: Detect new bar (M1)                                      |
//+------------------------------------------------------------------+
bool IsNewBar()
{
   static datetime lastBar = 0;
   datetime currentBar = iTime(_Symbol, PERIOD_M1, 0);
   if(currentBar != lastBar)
   {
      lastBar = currentBar;
      return true;
   }
   return false;
}

//+------------------------------------------------------------------+
//| Helper: Get indicator values (bar 1 = confirmed closed bar)      |
//+------------------------------------------------------------------+
bool GetIndicatorValues(double &ema8, double &ema13, double &ema21, double &ema34,
                        double &atr, double &rsi)
{
   double buf[];
   ArraySetAsSeries(buf, true);

   if(CopyBuffer(handleEMA8,  0, 1, 1, buf) <= 0) return false; ema8  = buf[0];
   if(CopyBuffer(handleEMA13, 0, 1, 1, buf) <= 0) return false; ema13 = buf[0];
   if(CopyBuffer(handleEMA21, 0, 1, 1, buf) <= 0) return false; ema21 = buf[0];
   if(CopyBuffer(handleEMA34, 0, 1, 1, buf) <= 0) return false; ema34 = buf[0];
   if(CopyBuffer(handleATR,   0, 1, 1, buf) <= 0) return false; atr   = buf[0];
   if(CopyBuffer(handleRSI,   0, 1, 1, buf) <= 0) return false; rsi   = buf[0];

   return true;
}

//+------------------------------------------------------------------+
//| Helper: EMA Ribbon fully bullish (8 > 13 > 21 > 34)             |
//+------------------------------------------------------------------+
bool IsRibbonBullish(double e8, double e13, double e21, double e34)
{
   return (e8 > e13 && e13 > e21 && e21 > e34);
}

//+------------------------------------------------------------------+
//| Helper: EMA Ribbon fully bearish (8 < 13 < 21 < 34)             |
//+------------------------------------------------------------------+
bool IsRibbonBearish(double e8, double e13, double e21, double e34)
{
   return (e8 < e13 && e13 < e21 && e21 < e34);
}

//+------------------------------------------------------------------+
//| Helper: Price retrace to EMA8 or EMA13 zone                     |
//| isBuy=true  → price should be near or below EMA8 (retrace up)   |
//| isBuy=false → price should be near or above EMA8 (retrace down)  |
//+------------------------------------------------------------------+
bool IsPriceRetrace(double price, double e8, double e13, bool isBuy)
{
   double zone = MathAbs(e13 - e8) * 0.5; // half the ribbon gap as tolerance
   if(isBuy)
      return (price <= e8 + zone && price >= e13 - zone);
   else
      return (price >= e8 - zone && price <= e13 + zone);
}

//+------------------------------------------------------------------+
//| Helper: Calculate lot size based on % risk and SL distance       |
//+------------------------------------------------------------------+
double CalcLotSize(double slDistance)
{
   if(slDistance <= 0) return 0.01;

   double equity      = AccountInfoDouble(ACCOUNT_EQUITY);
   double riskAmount  = equity * RiskPercent / 100.0;
   double tickValue   = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double tickSize    = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double pointValue  = tickValue / tickSize;

   double lots = riskAmount / (slDistance * pointValue);

   double minLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double stepLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

   lots = MathMax(minLot, MathMin(maxLot, MathRound(lots / stepLot) * stepLot));
   return lots;
}

//+------------------------------------------------------------------+
//| Helper: Open order                                               |
//+------------------------------------------------------------------+
void OpenOrder(ENUM_ORDER_TYPE type, double lots, double price, double sl, double tp)
{
   if(lots <= 0) return;

   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   sl = NormalizeDouble(sl, digits);
   tp = NormalizeDouble(tp, digits);
   price = NormalizeDouble(price, digits);

   MqlTradeRequest req = {};
   MqlTradeResult  res = {};

   req.action   = TRADE_ACTION_DEAL;
   req.symbol   = _Symbol;
   req.volume   = lots;
   req.type     = type;
   req.price    = price;
   req.sl       = sl;
   req.tp       = tp;
   req.magic    = MagicNumber;
   req.comment  = "JBM-EMA-Scalper";
   req.deviation = 10;
   req.type_filling = ORDER_FILLING_IOC;

   if(!OrderSend(req, res))
      Print("OrderSend failed: ", res.retcode, " | ", res.comment);
   else
      Print("Order opened: ", EnumToString(type), " lots=", lots,
            " sl=", sl, " tp=", tp);
}

//+------------------------------------------------------------------+
//| Helper: Count open positions for this EA                         |
//+------------------------------------------------------------------+
int CountOpenPositions()
{
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(PositionSelectByTicket(ticket))
         if(PositionGetString(POSITION_SYMBOL) == _Symbol &&
            PositionGetInteger(POSITION_MAGIC) == MagicNumber)
            count++;
   }
   return count;
}

//+------------------------------------------------------------------+
//| Helper: Manage trailing stop (runs on every tick)               |
//+------------------------------------------------------------------+
void ManageTrailingStop()
{
   double buf[];
   ArraySetAsSeries(buf, true);
   if(CopyBuffer(handleATR, 0, 0, 1, buf) <= 0) return;
   double atr = buf[0];

   double trailTrigger  = atr * TrailStart;
   double trailDistance = atr * TrailStep;

   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(!PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;

      ENUM_POSITION_TYPE ptype  = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      double openPrice          = PositionGetDouble(POSITION_PRICE_OPEN);
      double currentSL          = PositionGetDouble(POSITION_SL);
      double currentTP          = PositionGetDouble(POSITION_TP);

      if(ptype == POSITION_TYPE_BUY)
      {
         double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         if(bid - openPrice >= trailTrigger)
         {
            double newSL = NormalizeDouble(bid - trailDistance, digits);
            if(newSL > currentSL)
               ModifySL(ticket, newSL, currentTP);
         }
      }
      else if(ptype == POSITION_TYPE_SELL)
      {
         double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
         if(openPrice - ask >= trailTrigger)
         {
            double newSL = NormalizeDouble(ask + trailDistance, digits);
            if(newSL < currentSL || currentSL == 0)
               ModifySL(ticket, newSL, currentTP);
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Helper: Modify SL/TP on existing position                        |
//+------------------------------------------------------------------+
void ModifySL(ulong ticket, double newSL, double currentTP)
{
   MqlTradeRequest req = {};
   MqlTradeResult  res = {};

   req.action   = TRADE_ACTION_SLTP;
   req.position = ticket;
   req.symbol   = _Symbol;
   req.sl       = newSL;
   req.tp       = currentTP;

   if(!OrderSend(req, res))
      Print("ModifySL failed: ", res.retcode);
}

//+------------------------------------------------------------------+
//| Helper: Close all open positions for this EA                     |
//+------------------------------------------------------------------+
void CloseAllPositions()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(!PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;

      MqlTradeRequest req = {};
      MqlTradeResult  res = {};

      req.action   = TRADE_ACTION_DEAL;
      req.symbol   = _Symbol;
      req.position = ticket;
      req.volume   = PositionGetDouble(POSITION_VOLUME);
      req.deviation = 10;
      req.type_filling = ORDER_FILLING_IOC;

      ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      req.type  = (ptype == POSITION_TYPE_BUY) ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
      req.price = (ptype == POSITION_TYPE_BUY)
                  ? SymbolInfoDouble(_Symbol, SYMBOL_BID)
                  : SymbolInfoDouble(_Symbol, SYMBOL_ASK);

      if(!OrderSend(req, res))
         Print("CloseAllPositions failed ticket=", ticket, " code=", res.retcode);
   }
}
//+------------------------------------------------------------------+
