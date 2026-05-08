"""
JBM EMA Gold Scalper — Deep Loss Analysis
Tujuan: cari root cause kenapa EA boncos, bukan tuning buta
Data: GC=F daily 2023-2024 (2 tahun)
"""
import warnings; warnings.filterwarnings('ignore')
import pandas as pd
import numpy as np
import yfinance as yf

# ── 1. DATA ───────────────────────────────────────────────────────────────────
print("Pulling XAUUSD Daily 2025...")
df = yf.download("GC=F", start="2025-01-01", end="2025-12-31", interval="1d", progress=False)
df = df[['Open','High','Low','Close','Volume']].copy()
df.columns = ['open','high','low','close','volume']
df.index = pd.to_datetime(df.index, utc=True)
df = df.dropna()
print(f"Total bars: {len(df)} | {df.index[0].date()} → {df.index[-1].date()}\n")

# ── 2. INDICATORS ─────────────────────────────────────────────────────────────
for p in [8, 13, 21, 34]:
    df[f'ema{p}'] = df['close'].ewm(span=p, adjust=False).mean()

# RSI
delta = df['close'].diff()
gain  = delta.clip(lower=0).ewm(span=14, adjust=False).mean()
loss  = (-delta.clip(upper=0)).ewm(span=14, adjust=False).mean()
df['rsi'] = 100 - (100 / (1 + gain / loss.replace(0, np.nan)))

# ATR
df['atr'] = (df['high'] - df['low']).ewm(span=14, adjust=False).mean()

# ── 3. RIBBON CONDITIONS ──────────────────────────────────────────────────────
df['bull'] = (df['ema8']>df['ema13']) & (df['ema13']>df['ema21']) & (df['ema21']>df['ema34'])
df['bear'] = (df['ema8']<df['ema13']) & (df['ema13']<df['ema21']) & (df['ema21']<df['ema34'])
df['flat'] = ~df['bull'] & ~df['bear']

df['ribbon_width'] = (df['ema8'] - df['ema34']).abs()

# ── 4. RETRACE ENTRY ZONE (sama seperti EA) ───────────────────────────────────
df['zone']         = (df['ema8'] - df['ema13']).abs() * 1.5
df['sig_buy']      = df['bull'] & (df['close'] <= df['ema8']+df['zone']) & (df['close'] >= df['ema13']-df['zone']) & (df['rsi'] < 65)
df['sig_sell']     = df['bear'] & (df['close'] >= df['ema8']-df['zone']) & (df['close'] <= df['ema13']+df['zone']) & (df['rsi'] > 35)

# ── 5. SIMULATE TRADES ────────────────────────────────────────────────────────
def simulate(dataframe, sl_multi, tp_multi, label=""):
    results = []
    used = set()
    signals = dataframe[dataframe['sig_buy'] | dataframe['sig_sell']]

    for idx, row in signals.iterrows():
        if idx in used: continue
        is_buy = row['sig_buy']
        entry  = row['close']
        atr    = row['atr']
        sl     = entry - atr * sl_multi if is_buy else entry + atr * sl_multi
        tp     = entry + atr * tp_multi if is_buy else entry - atr * tp_multi

        future = dataframe.loc[idx:].iloc[1:15]
        outcome, bars_held = 'open', 0
        for _, bar in future.iterrows():
            bars_held += 1
            if is_buy:
                if bar['low']  <= sl: outcome = 'loss'; break
                if bar['high'] >= tp: outcome = 'win';  break
            else:
                if bar['high'] >= sl: outcome = 'loss'; break
                if bar['low']  <= tp: outcome = 'win';  break

        pnl = (tp - entry) if outcome == 'win' else (sl - entry) if outcome == 'loss' else 0
        if not is_buy: pnl = -pnl

        results.append({
            'dir': 'buy' if is_buy else 'sell',
            'outcome': outcome, 'pnl': pnl,
            'ribbon_width': row['ribbon_width'],
            'atr': atr, 'rsi': row['rsi'],
            'bars_held': bars_held,
            'year': idx.year, 'month': idx.month,
        })
        used.add(idx)

    return pd.DataFrame(results)

res = simulate(df, sl_multi=2.0, tp_multi=3.0)
closed = res[res['outcome'].isin(['win','loss'])].copy()

# ── 6. ANALISA ROOT CAUSE ─────────────────────────────────────────────────────
total = len(closed)
wins  = (closed['outcome']=='win').sum()
wr    = wins/total*100
be_wr = 2.0/(2.0+3.0)*100   # breakeven WR untuk R:R 1:1.5

print("="*58)
print("  ROOT CAUSE ANALYSIS — JBM EMA GOLD SCALPER")
print("="*58)
print(f"\nTotal trades: {total} | Win: {wins} ({wr:.1f}%) | Loss: {total-wins} ({100-wr:.1f}%)")
print(f"R:R 1:1.5 → Breakeven WR: {be_wr:.0f}%")
profit_flag = "PROFIT ✓" if wr >= be_wr else "BONCOS ✗"
print(f"Status: {profit_flag}\n")

# --- DIAGNOSA 1: Buy vs Sell
print("── [1] BUY vs SELL ──────────────────────────────────")
for d in ['buy','sell']:
    s = closed[closed['dir']==d]
    w = (s['outcome']=='win').sum()
    flag = "✓" if w/len(s)*100 >= be_wr else "✗ MASALAH"
    print(f"  {d:6s}: WR {w/len(s)*100:.1f}%  (n={len(s)}) {flag}")

# --- DIAGNOSA 2: Per tahun
print("\n── [2] PER TAHUN ────────────────────────────────────")
for yr in sorted(closed['year'].unique()):
    s = closed[closed['year']==yr]
    w = (s['outcome']=='win').sum()
    flag = "✓" if w/len(s)*100 >= be_wr else "✗"
    print(f"  {yr}: WR {w/len(s)*100:.1f}%  (n={len(s)}) {flag}")

# --- DIAGNOSA 3: Ribbon width
print("\n── [3] RIBBON WIDTH (entry terlalu late?) ───────────")
q33 = closed['ribbon_width'].quantile(0.33)
q66 = closed['ribbon_width'].quantile(0.66)
for label, grp in [
    (f"Narrow  (<{q33:.1f})",  closed[closed['ribbon_width'] <  q33]),
    (f"Medium  ({q33:.1f}-{q66:.1f})", closed[(closed['ribbon_width']>=q33)&(closed['ribbon_width']<q66)]),
    (f"Wide    (>{q66:.1f})",  closed[closed['ribbon_width'] >= q66]),
]:
    w = (grp['outcome']=='win').sum()
    flag = "✓" if w/len(grp)*100 >= be_wr else "✗ MASALAH"
    print(f"  {label}: WR {w/len(grp)*100:.1f}%  (n={len(grp)}) {flag}")

# --- DIAGNOSA 4: RSI zone
print("\n── [4] RSI SAAT ENTRY ───────────────────────────────")
bins = [(0,30,'oversold'),(30,50,'bearish zone'),(50,70,'bullish zone'),(70,100,'overbought')]
for lo, hi, lbl in bins:
    grp = closed[(closed['rsi']>=lo)&(closed['rsi']<hi)]
    if len(grp)==0: continue
    w = (grp['outcome']=='win').sum()
    flag = "✓" if w/len(grp)*100 >= be_wr else "✗"
    print(f"  RSI {lo}-{hi} ({lbl:14s}): WR {w/len(grp)*100:.1f}%  (n={len(grp)}) {flag}")

# --- DIAGNOSA 5: Apakah market trending atau ranging?
print("\n── [5] KONDISI MARKET (trending vs ranging) ─────────")
total_bars = len(df)
bull_pct = df['bull'].sum()/total_bars*100
bear_pct = df['bear'].sum()/total_bars*100
flat_pct = df['flat'].sum()/total_bars*100
print(f"  Bullish ribbon : {bull_pct:.1f}% waktu")
print(f"  Bearish ribbon : {bear_pct:.1f}% waktu")
print(f"  Flat/choppy    : {flat_pct:.1f}% waktu")
print(f"  → EA diam {flat_pct:.1f}% waktu (bagus), tapi entry di {bull_pct+bear_pct:.1f}%")

# --- DIAGNOSA 6: Consecutive losses
print("\n── [6] CONSECUTIVE LOSSES (DD analysis) ─────────────")
outcomes = closed['outcome'].tolist()
max_consec = cur = 0
for o in outcomes:
    cur = cur+1 if o=='loss' else 0
    max_consec = max(max_consec, cur)
print(f"  Max consecutive losses: {max_consec}")
print(f"  Dengan risk 0.5%/trade → max single DD streak: {max_consec*0.5:.1f}%")

# --- DIAGNOSA 7: Simulated SL/TP variations
print("\n── [7] WHAT-IF: R:R ALTERNATIVES ───────────────────")
for sl_m, tp_m in [(1.5,2.5),(2.0,3.0),(1.0,2.0),(1.5,3.0)]:
    r = simulate(df, sl_m, tp_m)
    c = r[r['outcome'].isin(['win','loss'])]
    if len(c)==0: continue
    w = (c['outcome']=='win').sum()
    wr2 = w/len(c)*100
    be2 = sl_m/(sl_m+tp_m)*100
    flag = "✓" if wr2 >= be2 else "✗"
    print(f"  SL={sl_m}x TP={tp_m}x (BE={be2:.0f}%): WR {wr2:.1f}%  {flag}")

print("\n── [8] KESIMPULAN ROOT CAUSE ────────────────────────")
# Auto-diagnose
buy_wr  = (closed[closed['dir']=='buy']['outcome']=='win').mean()*100
sell_wr = (closed[closed['dir']=='sell']['outcome']=='win').mean()*100
wide_wr = (closed[closed['ribbon_width']>=q66]['outcome']=='win').mean()*100

issues = []
if sell_wr < be_wr:
    issues.append(f"  ✗ SELL side WR {sell_wr:.1f}% < breakeven {be_wr:.0f}% → market bullish bias")
if wide_wr < be_wr:
    issues.append(f"  ✗ Wide ribbon WR {wide_wr:.1f}% → entry terlalu late (momentum habis)")
if max_consec >= 6:
    issues.append(f"  ✗ {max_consec} consecutive losses → DD spike besar meski WR overall oke")
if buy_wr >= be_wr:
    issues.append(f"  ✓ BUY side sehat WR {buy_wr:.1f}%")

for i in issues:
    print(i)
print("="*58)
