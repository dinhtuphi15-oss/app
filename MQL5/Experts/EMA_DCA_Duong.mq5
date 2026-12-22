//+------------------------------------------------------------------+
//| EMA_DCA_Duong.mq5                                                |
//| DCA duong (nhoi lenh khi dang thang) theo EMA 10-20-30, chi Long |
//|                                                                  |
//| Lenh 1: H1 co EMA10>EMA20>EMA30, M5 vua giao cat thanh xu huong  |
//|         tang. SL duoi day gan nhat, rui ro 1R (1% von).          |
//| Lenh 2: gia chay +1R. SL lenh 1 ve hoa von, lenh 2 rui ro 1R,    |
//|         SL chung voi lenh 1.                                     |
//| Lenh 3, 4: gia hoi ve gan EMA30 M5. Rui ro = lai con lai tai SL|
//| Chot:   lenh 4 dat 3R thi dong tat ca. Truoc do chi thoat bang SL|
//+------------------------------------------------------------------+
#property copyright "EMA DCA Duong"
#property version   "1.00"

#include <Trade/Trade.mqh>

enum ENUM_ADD_RISK
  {
   ADD_RISK_OPEN_PROFIT = 0,   // Toan bo lai dang mo (NGUY HIEM: co the am rat nang)
   ADD_RISK_LOCKED      = 1    // Lai con lai tai SL chung (dinh SL chuoi ~ hoa von)
  };

input double          InpRiskPercent  = 1.0;    // 1R = % von (balance)
input double          InpFinalTP_R    = 3.0;    // Chot tat ca khi lenh 4 dat (R)
input ENUM_ADD_RISK   InpAddRisk      = ADD_RISK_LOCKED; // Rui ro cua lenh 3 va 4
input double          InpAddRiskPct   = 100.0;  // % so lai dung lam rui ro cho lenh 3 va 4
input int             InpEmaFast      = 10;     // EMA nhanh
input int             InpEmaMid       = 20;     // EMA giua
input int             InpEmaSlow      = 30;     // EMA cham
input ENUM_TIMEFRAMES InpTrendTF      = PERIOD_H1; // Khung xu huong
input ENUM_TIMEFRAMES InpEntryTF      = PERIOD_M5; // Khung vao lenh
input int             InpSwingWing    = 3;      // So nen moi ben de xac nhan day
input int             InpSwingLookback= 60;     // So nen toi da tim day
input double          InpSLBufferATR  = 0.10;   // SL thap hon day (x ATR)
input double          InpMinSLATR     = 0.50;   // Khoang cach SL toi thieu (x ATR)
input double          InpNearEmaATR   = 0.20;   // "Gan EMA30": trong khoang (x ATR)
input double          InpAwayEmaATR   = 0.50;   // Gia phai roi xa EMA30 truoc khi hoi (x ATR)
input int             InpMaxSpreadPts = 0;      // Spread toi da (point), 0 = khong loc
input double          InpMaxMarginPct = 80.0;   // Moi lenh dung toi da % margin con trong
input ulong           InpMagic        = 102030; // Magic (EA dung tu so nay den +3)

CTrade   g_trade;
int      g_hTrend[3];
int      g_hEntry[3];
int      g_hAtr = INVALID_HANDLE;
datetime g_lastBar = 0;
datetime g_nextSend = 0;     // chan gui lenh lien tuc
datetime g_nextModify = 0;   // chan sua SL/TP lien tuc

// Trang thai chuoi lenh, doc lai tu cac vi the o moi tick (chay lai EA khong mat)
int      g_stage;            // so thu tu lenh cao nhat dang mo, 0 = khong co
ulong    g_ticket[4];
double   g_open[4];
double   g_sl[4];
double   g_tp[4];
double   g_lots[4];
datetime g_time[4];
double   g_profit;           // tong lai dang mo (gom swap)
double   g_stop;             // SL chung = SL cao nhat trong chuoi

//+------------------------------------------------------------------+
int OnInit()
  {
   if(AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
     {
      Print("EA can tai khoan HEDGING de moi lenh co SL rieng.");
      return(INIT_FAILED);
     }
   if(InpRiskPercent <= 0 || InpFinalTP_R <= 0 || InpAddRiskPct <= 0 || InpMinSLATR <= 0 ||
      InpSwingWing < 1 || InpSwingLookback <= 2 * InpSwingWing ||
      InpMaxMarginPct <= 0 || InpMaxMarginPct > 100 ||
      InpEmaFast >= InpEmaMid || InpEmaMid >= InpEmaSlow)
     {
      Print("Cai dat khong hop le.");
      return(INIT_PARAMETERS_INCORRECT);
     }

   int periods[3];
   periods[0] = InpEmaFast;
   periods[1] = InpEmaMid;
   periods[2] = InpEmaSlow;
   for(int i = 0; i < 3; i++)
     {
      g_hTrend[i] = iMA(_Symbol, InpTrendTF, periods[i], 0, MODE_EMA, PRICE_CLOSE);
      g_hEntry[i] = iMA(_Symbol, InpEntryTF, periods[i], 0, MODE_EMA, PRICE_CLOSE);
      if(g_hTrend[i] == INVALID_HANDLE || g_hEntry[i] == INVALID_HANDLE)
         return(INIT_FAILED);
     }
   g_hAtr = iATR(_Symbol, InpEntryTF, 14);
   if(g_hAtr == INVALID_HANDLE)
      return(INIT_FAILED);

   g_trade.SetDeviationInPoints(20);
   g_trade.SetTypeFillingBySymbol(_Symbol);
   g_lastBar = iTime(_Symbol, InpEntryTF, 0);   // khong vao lenh giua nen khi vua gan EA
   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   for(int i = 0; i < 3; i++)
     {
      IndicatorRelease(g_hTrend[i]);
      IndicatorRelease(g_hEntry[i]);
     }
   IndicatorRelease(g_hAtr);
  }

//+------------------------------------------------------------------+
void OnTick()
  {
   LoadChain();
   SyncStops();
   if(g_stage == 1)
      TrySecond();

   datetime bar = iTime(_Symbol, InpEntryTF, 0);
   if(bar == 0 || bar == g_lastBar)
      return;
   if(g_stage == 0 || g_stage == 2 || g_stage == 3)
     {
      double fast, mid, slow, atr;
      bool trendUp;
      if(!ReadEma(g_hEntry[0], g_hEntry[1], g_hEntry[2], 1, fast, mid, slow) ||
         !ReadValue(g_hAtr, 1, atr) || atr <= 0 || !TrendUp(trendUp))
         return;                                // du lieu chua san sang, thu lai tick sau
      if(trendUp)
        {
         if(g_stage == 0)
            TryFirst(fast, mid, slow, atr);
         else
            TryPullbackAdd(slow, atr);
        }
     }
   g_lastBar = bar;
  }

//+------------------------------------------------------------------+
//| Tin hieu                                                         |
//+------------------------------------------------------------------+
bool ReadValue(const int handle, const int shift, double &value)
  {
   double buf[1];
   if(CopyBuffer(handle, 0, shift, 1, buf) != 1)
      return(false);
   value = buf[0];
   return(true);
  }

bool ReadEma(const int h1, const int h2, const int h3, const int shift,
             double &fast, double &mid, double &slow)
  {
   return(ReadValue(h1, shift, fast) && ReadValue(h2, shift, mid) && ReadValue(h3, shift, slow));
  }

// Dung nen H1 da dong de tin hieu khong bi ve lai
bool TrendUp(bool &up)
  {
   double f, m, s;
   if(!ReadEma(g_hTrend[0], g_hTrend[1], g_hTrend[2], 1, f, m, s))
      return(false);
   up = (f > m && m > s);
   return(true);
  }

void TryFirst(const double fast, const double mid, const double slow, const double atr)
  {
   double pf, pm, ps;
   if(!(fast > mid && mid > slow))
      return;
   if(!ReadEma(g_hEntry[0], g_hEntry[1], g_hEntry[2], 2, pf, pm, ps))
      return;
   if(pf > pm && pm > ps)
      return;                                   // da xep tang tu truoc, khong phai giao cat moi

   double sl = SwingStop(atr);
   if(sl > 0)
      OpenStage(1, sl, RiskMoney());
  }

void TrySecond()
  {
   double entry = NormPrice(g_open[0]);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   string key = StringFormat("EMADCA_%I64d_%I64u_%s",
                             (long)AccountInfoInteger(ACCOUNT_LOGIN), InpMagic, _Symbol);
   if(g_sl[0] <= 0)
      return;                                   // SL bi xoa tay, khong biet 1R la bao nhieu

   if(g_sl[0] < entry - _Point / 2)             // chua ve hoa von
     {
      double trigger = g_open[0] + (g_open[0] - g_sl[0]);
      if(bid < trigger || TimeCurrent() < g_nextModify)
         return;
      GlobalVariableSet(key, trigger);          // nho moc +1R phong khi lenh 2 phai gui lai
      if(!g_trade.PositionModify(g_ticket[0], entry, g_tp[0]))
        {
         g_nextModify = TimeCurrent() + 5;
         return;
        }
      g_sl[0] = entry;
      g_stop = entry;
     }
   if(!GlobalVariableCheck(key) || bid < GlobalVariableGet(key))
      return;
   OpenStage(2, entry, RiskMoney());
  }

void TryPullbackAdd(const double ema, const double atr)
  {
   // Nen vua dong cham vung EMA30 va giu duoc phia tren
   if(iLow(_Symbol, InpEntryTF, 1) > ema + InpNearEmaATR * atr ||
      iClose(_Symbol, InpEntryTF, 1) <= ema)
      return;

   // Ke tu lenh truoc, gia phai tung roi xa EMA30 roi moi hoi ve
   bool away = false;
   int from = iBarShift(_Symbol, InpEntryTF, g_time[g_stage - 1]);
   for(int i = 2; i < from && !away; i++)
     {
      double e;
      if(!ReadValue(g_hEntry[2], i, e))
         return;
      away = (iLow(_Symbol, InpEntryTF, i) > e + InpAwayEmaATR * atr);
     }
   if(!away)
      return;

   // DCA duong: chi nhoi khi moi lenh truoc deu dang lai
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   for(int i = 0; i < g_stage; i++)
      if(g_ticket[i] != 0 && bid <= g_open[i])
         return;

   double sl = SwingStop(atr);
   if(sl <= 0)
      return;
   sl = MathMax(sl, g_stop);                    // SL chung khong bao gio ha xuong

   double risk = g_profit;
   if(InpAddRisk == ADD_RISK_LOCKED)
     {
      risk = 0;
      for(int i = 0; i < g_stage; i++)
        {
         double p;
         if(g_ticket[i] == 0)
            continue;
         if(!OrderCalcProfit(ORDER_TYPE_BUY, _Symbol, g_lots[i], g_open[i], sl, p))
            return;
         risk += p;
        }
     }
   risk *= InpAddRiskPct / 100.0;
   if(risk > 0)
      OpenStage(g_stage + 1, sl, risk);
  }

// SL duoi day gan nhat: tu day da xac nhan gan nhat den hien tai, lay gia thap nhat
double SwingStop(const double atr)
  {
   double low = 0;
   for(int i = 1; i <= InpSwingLookback; i++)
     {
      double x = iLow(_Symbol, InpEntryTF, i);
      if(x <= 0)
         return(0);
      if(low == 0 || x < low)
         low = x;
      if(i <= InpSwingWing)
         continue;
      bool pivot = true;
      for(int k = 1; k <= InpSwingWing && pivot; k++)
         pivot = (x <= iLow(_Symbol, InpEntryTF, i - k) && x < iLow(_Symbol, InpEntryTF, i + k));
      if(pivot)
         break;
     }
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   return(NormPrice(MathMin(low - InpSLBufferATR * atr, bid - InpMinSLATR * atr)));
  }

//+------------------------------------------------------------------+
//| Vao lenh va khoi luong                                           |
//+------------------------------------------------------------------+
double RiskMoney()
  {
   // Balance khong doi khi chuoi dang mo nen lenh 1 va lenh 2 cung mot R
   return(AccountInfoDouble(ACCOUNT_BALANCE) * InpRiskPercent / 100.0);
  }

double NormPrice(const double price)
  {
   double tick = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tick <= 0)
      tick = _Point;
   return(NormalizeDouble(MathRound(price / tick) * tick, _Digits));
  }

double CalcLots(const double entry, const double sl, const double risk)
  {
   double loss, margin;
   if(!OrderCalcProfit(ORDER_TYPE_BUY, _Symbol, 1.0, entry, sl, loss) || loss >= 0)
      return(0);
   double lots = risk / -loss;

   if(!OrderCalcMargin(ORDER_TYPE_BUY, _Symbol, 1.0, entry, margin))
      return(0);
   if(margin > 0)
     {
      double cap = AccountInfoDouble(ACCOUNT_MARGIN_FREE) * InpMaxMarginPct / 100.0 / margin;
      if(lots > cap)
        {
         PrintFormat("Giam vol %.2f -> %.2f lot vi gioi han margin", lots, cap);
         lots = cap;
        }
     }
   double maxLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   if(lots > maxLot)
     {
      PrintFormat("Giam vol %.2f -> %.2f lot vi broker gioi han", lots, maxLot);
      lots = maxLot;
     }

   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(step <= 0)
      return(0);
   lots = NormalizeDouble(MathFloor(lots / step + 0.0000001) * step, 8);
   // Khong nang len lot toi thieu vi se vuot rui ro
   if(lots < SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN))
      return(0);
   return(lots);
  }

bool OpenStage(const int stage, const double sl, const double risk)
  {
   if(TimeCurrent() < g_nextSend)
      return(false);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(InpMaxSpreadPts > 0 && ask - bid > InpMaxSpreadPts * _Point)
      return(false);
   if(bid - sl <= SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point)
      return(false);

   g_nextSend = TimeCurrent() + 5;
   double lots = CalcLots(ask, sl, risk);
   if(lots <= 0)
     {
      PrintFormat("Bo qua lenh %d: rui ro %.2f khong du lot toi thieu hoac thieu margin", stage, risk);
      return(false);
     }
   g_trade.SetExpertMagicNumber(InpMagic + (ulong)(stage - 1));   // magic luu so thu tu lenh
   bool ok = g_trade.Buy(lots, _Symbol, 0.0, sl, 0.0, StringFormat("EMA DCA %d", stage));
   uint code = g_trade.ResultRetcode();
   ok = ok && (code == TRADE_RETCODE_DONE || code == TRADE_RETCODE_DONE_PARTIAL);
   PrintFormat("Lenh %d: %.2f lot, SL %s, rui ro %.2f, ket qua %u", stage, lots,
               DoubleToString(sl, _Digits), risk, code);
   return(ok);
  }

//+------------------------------------------------------------------+
//| Quan ly chuoi lenh                                               |
//+------------------------------------------------------------------+
void LoadChain()
  {
   g_stage = 0;
   g_profit = 0;
   g_stop = 0;
   for(int i = 0; i < 4; i++)
      g_ticket[i] = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;
      ulong magic = (ulong)PositionGetInteger(POSITION_MAGIC);
      if(magic < InpMagic || magic > InpMagic + 3)
         continue;
      int k = (int)(magic - InpMagic);
      g_ticket[k] = ticket;
      g_open[k] = PositionGetDouble(POSITION_PRICE_OPEN);
      g_sl[k]   = PositionGetDouble(POSITION_SL);
      g_tp[k]   = PositionGetDouble(POSITION_TP);
      g_lots[k] = PositionGetDouble(POSITION_VOLUME);
      g_time[k] = (datetime)PositionGetInteger(POSITION_TIME);
      g_profit += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      g_stop = MathMax(g_stop, g_sl[k]);
      g_stage = (int)MathMax(g_stage, k + 1);
     }
  }

// Dua SL ca chuoi ve SL chung, va dat TP chung khi da co lenh 4.
// Chay moi tick nen neu mot lan sua that bai thi se tu sua lai.
void SyncStops()
  {
   if(g_stage < 2 || TimeCurrent() < g_nextModify)
      return;
   double tp = 0;
   if(g_stage == 4)
      tp = NormPrice(g_open[3] + InpFinalTP_R * (g_open[3] - g_sl[3]));
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   for(int i = 0; i < 4; i++)
     {
      if(g_ticket[i] == 0)
         continue;
      double wantTp = (tp > 0 ? tp : g_tp[i]);
      if(g_sl[i] >= g_stop - _Point / 2 && MathAbs(g_tp[i] - wantTp) < _Point / 2)
         continue;
      bool ok;
      if(bid <= g_stop || (tp > 0 && bid >= tp))
         ok = g_trade.PositionClose(g_ticket[i]);   // gia da vuot moc, dong luon
      else
         ok = g_trade.PositionModify(g_ticket[i], g_stop, wantTp);
      if(!ok)
         g_nextModify = TimeCurrent() + 5;
     }
  }
//+------------------------------------------------------------------+
