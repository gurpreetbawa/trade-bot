#property copyright "GPT-5.1 Codex"
#property version   "1.00"
#property strict

#include <Trade/Trade.mqh>
#include <Trade/PositionInfo.mqh>

input string          InpSymbol            = "";          // Leave empty to trade current chart symbol
input ENUM_TIMEFRAMES InpSignalTF          = PERIOD_H1;   // Timeframe used for the signal
input double          InpFixedLots         = 0.00;        // >0 to override risk-based sizing
input double          InpRiskPercent       = 1.0;         // Risk % per trade (only if fixed lots = 0)
input uint            InpMaxSpreadPoints   = 25;          // Abort trades when spread above this value
input ulong           InpMagicNumber       = 56001;       // Magic number to tag trades
input uint            InpSlippagePoints    = 15;          // Allowed slippage when executing
input bool            InpAllowLong         = true;
input bool            InpAllowShort        = true;
input bool            InpCloseOpposite     = true;        // Close opposing trades on new signal

input group           "Signal"
input int             InpFastMAPeriod      = 21;
input int             InpSlowMAPeriod      = 55;
input ENUM_MA_METHOD  InpMAMethod          = MODE_EMA;
input ENUM_APPLIED_PRICE InpAppliedPrice   = PRICE_CLOSE;
input int             InpAtrPeriod         = 14;
input double          InpAtrStopMultiplier = 2.0;
input double          InpTakeProfitRR      = 2.0;         // Take profit = stop * RR

input group           "Trade management"
input bool            InpUseTrailing       = true;
input double          InpTrailingATR       = 1.0;         // ATR multiple for trailing stop
input double          InpBreakEvenRR       = 1.0;         // Move SL to BE after RR reached (0 = disabled)

CTrade        trade;
CPositionInfo position;

int           g_fastHandle  = INVALID_HANDLE;
int           g_slowHandle  = INVALID_HANDLE;
int           g_atrHandle   = INVALID_HANDLE;
string        g_symbol      = "";
datetime      g_lastBarTime = 0;

//--- helpers -------------------------------------------------------------
int  VolumeDigits(double step);
bool EnsureIndicators();
bool FetchSignalValues(double &fastNow, double &fastPrev, double &slowNow, double &slowPrev);
bool GetAtr(double &atrValue);
bool IsNewBar();
bool HasPosition(const ENUM_POSITION_TYPE type);
bool CheckSpread(const MqlTick &tick);
double CalculateVolume(const double stopDistance);
double NormalizePrice(const double price);
void  ClosePositions(const ENUM_POSITION_TYPE type);
void  ManageOpenPositions(const MqlTick &tick);
void  TrailPosition(const ulong ticket, const ENUM_POSITION_TYPE type, const MqlTick &tick, const double atrValue);
void  EvaluateSignals(const MqlTick &tick);

//--- init/deinit --------------------------------------------------------
int OnInit()
{
   g_symbol = (InpSymbol == "" ? _Symbol : InpSymbol);

   if(!SymbolInfoInteger(g_symbol, SYMBOL_SELECT))
   {
      if(!SymbolSelect(g_symbol, true))
      {
         Print("Failed to select symbol ", g_symbol);
         return(INIT_FAILED);
      }
   }

   trade.SetExpertMagicNumber(InpMagicNumber);
   trade.SetDeviationInPoints(InpSlippagePoints);

   if(!EnsureIndicators())
      return(INIT_FAILED);

   Print("AdaptiveTrendEA initialized on ", g_symbol, " using timeframe ", EnumToString(InpSignalTF));
   return(INIT_SUCCEEDED);
}

void OnDeinit(const int reason)
{
   if(g_fastHandle != INVALID_HANDLE)
      IndicatorRelease(g_fastHandle);
   if(g_slowHandle != INVALID_HANDLE)
      IndicatorRelease(g_slowHandle);
   if(g_atrHandle != INVALID_HANDLE)
      IndicatorRelease(g_atrHandle);

   Print("AdaptiveTrendEA deinitialized. Reason: ", reason);
}

//--- main tick ----------------------------------------------------------
void OnTick()
{
   if(g_symbol == "")
      return;

   MqlTick tick;
   if(!SymbolInfoTick(g_symbol, tick))
      return;

   ManageOpenPositions(tick);

   if(!IsNewBar())
      return;

   EvaluateSignals(tick);
}

//--- indicator setup ----------------------------------------------------
bool EnsureIndicators()
{
   g_fastHandle = iMA(g_symbol, InpSignalTF, InpFastMAPeriod, 0, InpMAMethod, InpAppliedPrice);
   g_slowHandle = iMA(g_symbol, InpSignalTF, InpSlowMAPeriod, 0, InpMAMethod, InpAppliedPrice);
   g_atrHandle  = iATR(g_symbol, InpSignalTF, InpAtrPeriod);

   if(g_fastHandle == INVALID_HANDLE || g_slowHandle == INVALID_HANDLE || g_atrHandle == INVALID_HANDLE)
   {
      Print("Failed to create indicators. Check parameters.");
      return(false);
   }

   return(true);
}

bool FetchSignalValues(double &fastNow, double &fastPrev, double &slowNow, double &slowPrev)
{
   double fast[2];
   double slow[2];

   if(CopyBuffer(g_fastHandle, 0, 1, 2, fast) != 2)
      return(false);
   if(CopyBuffer(g_slowHandle, 0, 1, 2, slow) != 2)
      return(false);

   fastNow = fast[0];
   fastPrev = fast[1];
   slowNow = slow[0];
   slowPrev = slow[1];
   return(true);
}

bool GetAtr(double &atrValue)
{
   double atr[1];
   if(CopyBuffer(g_atrHandle, 0, 1, 1, atr) != 1)
      return(false);

   atrValue = atr[0];
   return(atrValue > 0.0);
}

bool IsNewBar()
{
   datetime currentBar = iTime(g_symbol, InpSignalTF, 0);
   if(currentBar <= g_lastBarTime)
      return(false);

   g_lastBarTime = currentBar;
   return(true);
}

//--- position helpers ---------------------------------------------------
bool HasPosition(const ENUM_POSITION_TYPE type)
{
   for(int i = PositionsTotal() - 1; i >= 0; --i)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;
      if(!PositionSelectByTicket(ticket))
         continue;

      if(PositionGetString(POSITION_SYMBOL) == g_symbol &&
         PositionGetInteger(POSITION_MAGIC) == (long)InpMagicNumber &&
         PositionGetInteger(POSITION_TYPE) == type)
      {
         return(true);
      }
   }
   return(false);
}

bool CheckSpread(const MqlTick &tick)
{
   double point = SymbolInfoDouble(g_symbol, SYMBOL_POINT);
   if(point <= 0.0)
      return(false);

   double spreadPoints = (tick.ask - tick.bid) / point;
   return(spreadPoints <= InpMaxSpreadPoints);
}

double CalculateVolume(const double stopDistance)
{
   if(InpFixedLots > 0.0)
      return(InpFixedLots);

   if(InpRiskPercent <= 0.0 || stopDistance <= 0.0)
      return(0.0);

   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   double tickValue = SymbolInfoDouble(g_symbol, SYMBOL_TRADE_TICK_VALUE);
   double tickSize = SymbolInfoDouble(g_symbol, SYMBOL_TRADE_TICK_SIZE);
   double minLot = SymbolInfoDouble(g_symbol, SYMBOL_VOLUME_MIN);
   double maxLot = SymbolInfoDouble(g_symbol, SYMBOL_VOLUME_MAX);
   double lotStep = SymbolInfoDouble(g_symbol, SYMBOL_VOLUME_STEP);

   if(tickValue <= 0.0 || tickSize <= 0.0 || lotStep <= 0.0)
      return(0.0);

   double riskAmount = balance * (InpRiskPercent / 100.0);
   double valuePerLot = (stopDistance / tickSize) * tickValue;
   if(valuePerLot <= 0.0)
      return(0.0);

   double rawVolume = riskAmount / valuePerLot;
   int digits = VolumeDigits(lotStep);
   double normalized = NormalizeDouble(MathFloor(rawVolume / lotStep) * lotStep, digits);

   normalized = MathMax(minLot, normalized);
   normalized = MathMin(maxLot, normalized);

   return(normalized);
}

int VolumeDigits(double step)
{
   if(step <= 0.0)
      return(2);
   double digits = -MathLog10(step);
   if(digits < 0.0)
      digits = 0.0;
   return((int)MathCeil(digits));
}

double NormalizePrice(const double price)
{
   int digits = (int)SymbolInfoInteger(g_symbol, SYMBOL_DIGITS);
   return(NormalizeDouble(price, digits));
}

void ClosePositions(const ENUM_POSITION_TYPE type)
{
   for(int i = PositionsTotal() - 1; i >= 0; --i)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;

      if(PositionGetString(POSITION_SYMBOL) != g_symbol ||
         PositionGetInteger(POSITION_MAGIC) != (long)InpMagicNumber)
      {
         continue;
      }

      if(PositionGetInteger(POSITION_TYPE) == type)
      {
         trade.PositionClose(ticket);
      }
   }
}

//--- trade management ---------------------------------------------------
void ManageOpenPositions(const MqlTick &tick)
{
   if(PositionsTotal() == 0)
      return;

   double atr;
   if(!GetAtr(atr))
      return;

   for(int i = PositionsTotal() - 1; i >= 0; --i)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;

      if(PositionGetString(POSITION_SYMBOL) != g_symbol ||
         PositionGetInteger(POSITION_MAGIC) != (long)InpMagicNumber)
      {
         continue;
      }

      ENUM_POSITION_TYPE type = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      if(InpUseTrailing)
         TrailPosition(ticket, type, tick, atr);

      if(InpBreakEvenRR > 0.0)
      {
         double entry = PositionGetDouble(POSITION_PRICE_OPEN);
         double stop = PositionGetDouble(POSITION_SL);
         double current = PositionGetDouble(POSITION_PRICE_CURRENT);
         double distance = MathAbs(entry - stop);
         if(distance <= 0.0)
            continue;

         double rr = 0.0;
         if(type == POSITION_TYPE_BUY)
            rr = (current - entry) / distance;
         else
            rr = (entry - current) / distance;

         if(rr >= InpBreakEvenRR)
         {
            double newSL = NormalizePrice(entry);
            if((type == POSITION_TYPE_BUY && newSL > stop) ||
               (type == POSITION_TYPE_SELL && newSL < stop))
            {
               trade.PositionModify(ticket, newSL, PositionGetDouble(POSITION_TP));
            }
         }
      }
   }
}

void TrailPosition(const ulong ticket, const ENUM_POSITION_TYPE type, const MqlTick &tick, const double atrValue)
{
   double stopDistance = atrValue * InpTrailingATR;
   if(stopDistance <= 0.0)
      return;

   double point = SymbolInfoDouble(g_symbol, SYMBOL_POINT);
   double minStop = SymbolInfoInteger(g_symbol, SYMBOL_TRADE_STOPS_LEVEL) * point;
   stopDistance = MathMax(stopDistance, minStop);

   double desiredSL;
   if(type == POSITION_TYPE_BUY)
      desiredSL = NormalizePrice(tick.bid - stopDistance);
   else
      desiredSL = NormalizePrice(tick.ask + stopDistance);

   double currentSL = PositionGetDouble(POSITION_SL);
   double currentTP = PositionGetDouble(POSITION_TP);

   if(type == POSITION_TYPE_BUY && desiredSL <= currentSL)
      return;
   if(type == POSITION_TYPE_SELL && desiredSL >= currentSL)
      return;

   trade.PositionModify(ticket, desiredSL, currentTP);
}

//--- signal evaluation --------------------------------------------------
void EvaluateSignals(const MqlTick &tick)
{
   if(!CheckSpread(tick))
      return;

   double fastNow, fastPrev, slowNow, slowPrev;
   if(!FetchSignalValues(fastNow, fastPrev, slowNow, slowPrev))
      return;

   double atr;
   if(!GetAtr(atr))
      return;

   double stopDistance = atr * InpAtrStopMultiplier;
   if(stopDistance <= 0.0)
      return;

   bool bullishCross = (fastPrev <= slowPrev && fastNow > slowNow);
   bool bearishCross = (fastPrev >= slowPrev && fastNow < slowNow);

   if(bullishCross && InpAllowLong)
   {
      if(InpCloseOpposite)
         ClosePositions(POSITION_TYPE_SELL);

      if(!HasPosition(POSITION_TYPE_BUY))
      {
         double volume = CalculateVolume(stopDistance);
         if(volume > 0.0)
         {
            double sl = NormalizePrice(tick.ask - stopDistance);
            double tp = NormalizePrice(tick.ask + stopDistance * InpTakeProfitRR);
            trade.PositionOpen(g_symbol, ORDER_TYPE_BUY, volume, 0.0, sl, tp);
         }
      }
   }
   else if(bearishCross && InpAllowShort)
   {
      if(InpCloseOpposite)
         ClosePositions(POSITION_TYPE_BUY);

      if(!HasPosition(POSITION_TYPE_SELL))
      {
         double volume = CalculateVolume(stopDistance);
         if(volume > 0.0)
         {
            double sl = NormalizePrice(tick.bid + stopDistance);
            double tp = NormalizePrice(tick.bid - stopDistance * InpTakeProfitRR);
            trade.PositionOpen(g_symbol, ORDER_TYPE_SELL, volume, 0.0, sl, tp);
         }
      }
   }
}

