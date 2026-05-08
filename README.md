# JBM EMA Gold Scalper

XAUUSD M1 Scalping Expert Advisor for MetaTrader 5.

## Strategy
- **EMA Ribbon 8 / 13 / 21 / 34** — entry only when ribbon fully aligned
- **Retrace entry** — tidak chase breakout, tunggu price pull back ke EMA8/13
- **RSI filter** — hindari entry di kondisi exhausted
- **ATR-based SL/TP** — dynamic, menyesuaikan volatilitas XAUUSD

## Risk Management
- Risk per trade: 0.5% equity (configurable)
- Daily DD circuit breaker: 4.5% (buffer sebelum limit prop firm 5%)
- Total DD circuit breaker: 9.0% (buffer sebelum limit 10%)
- Max 1 posisi aktif sekaligus

## Session Filter (GMT)
| Session | Jam GMT | Default |
|---------|---------|---------|
| Asian | 00:00–08:00 | Off |
| London | 08:00–12:00 | On |
| New York | 13:00–17:00 | On |

## Broker Target
- IC Markets (Raw Spread account, MT5)
- Spread filter: max 30 pts (0.30 pip)

## Backtest Settings (MT5 Strategy Tester)
```
Symbol:    XAUUSD
Timeframe: M1
Model:     Every tick based on real ticks
Period:    Jan 2024 – Dec 2024
Spread:    Current
Deposit:   10,000 USD
```

## Target Metrics
| Metric | Target |
|--------|--------|
| Profit Factor | > 1.5 |
| Win Rate | > 40% |
| Max Drawdown | < 8% |
| Monthly Return | 4–8% |

## Installation
1. Copy `JBMEMAGoldScalper.mq5` ke folder `MQL5/Experts/`
2. Compile di MetaEditor
3. Attach ke chart XAUUSD M1
4. Jalankan di demo dulu minimal 1 minggu sebelum prop firm challenge
