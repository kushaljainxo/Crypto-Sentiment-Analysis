CREATE DATABASE IF NOT EXISTS bitcoin;
USE bitcoin;
CREATE OR REPLACE VIEW daily_trading_stats AS
SELECT 
    DATE(t.`time`) AS trade_date,
    f.classification,
    COUNT(*) AS trades,
    SUM(t.`closedPnL`) AS total_pnl,
    AVG(t.`closedPnL`) AS avg_pnl_per_trade,
    -- win rate (share of winning trades)
    AVG(CASE WHEN t.`closedPnL` > 0 THEN 1 ELSE 0 END) AS win_rate,
    -- trade-count shares
    AVG(CASE WHEN t.side = 'buy'  THEN 1 ELSE 0 END) AS long_trade_share,
    AVG(CASE WHEN t.side = 'sell' THEN 1 ELSE 0 END) AS short_trade_share,
    -- notional (USD) shares
    SUM(CASE WHEN t.side = 'buy'  THEN t.size_usd ELSE 0 END) / NULLIF(SUM(t.size_usd),0) AS long_usd_share,
    SUM(CASE WHEN t.side = 'sell' THEN t.size_usd ELSE 0 END) / NULLIF(SUM(t.size_usd),0) AS short_usd_share,
    -- average trade size (USD)
    AVG(t.size_usd) AS avg_size_usd
FROM historical_data t
JOIN fear_greed_index f
  ON DATE(t.`time`) = f.`date`
-- Uncomment to restrict to 2024+ only:
-- WHERE DATE(t.`time`) >= '2024-01-01'
GROUP BY trade_date, f.classification
ORDER BY trade_date;


-- Summary by regime
SELECT 
    classification,
    AVG(total_pnl)        AS avg_daily_pnl,
    AVG(win_rate)         AS avg_win_rate,
    AVG(long_trade_share) AS avg_long_trade_share,
    AVG(short_trade_share) AS avg_short_trade_share,
    AVG(long_usd_share)   AS avg_long_usd_share,
    AVG(short_usd_share)  AS avg_short_usd_share,
    AVG(avg_size_usd)     AS avg_trade_size_usd
FROM daily_trading_stats
GROUP BY classification
ORDER BY avg_daily_pnl DESC;


-- Historical sentiment transition matrix
SELECT 
    prev.classification AS from_sentiment,
    curr.classification AS to_sentiment,
    COUNT(*) AS transitions,
    COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY prev.classification) AS transition_prob
FROM fear_greed_index curr
JOIN fear_greed_index prev 
  ON prev.`date` = DATE_SUB(curr.`date`, INTERVAL 1 DAY)
GROUP BY prev.classification, curr.classification
ORDER BY prev.classification, transition_prob DESC;


-- Probabilistic next-day sentiment for 2024+
WITH trans AS (
  SELECT 
      prev.classification AS today,
      curr.classification AS tomorrow,
      COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY prev.classification) AS probability
  FROM fear_greed_index curr
  JOIN fear_greed_index prev 
    ON prev.`date` = DATE_SUB(curr.`date`, INTERVAL 1 DAY)
  GROUP BY prev.classification, curr.classification
)
SELECT 
    d.trade_date,
    f.classification         AS today_sentiment,
    t.tomorrow               AS next_day_sentiment,
    t.probability
FROM (
    SELECT DISTINCT DATE(`time`) AS trade_date
    FROM historical_data
    WHERE DATE(`time`) >= '2024-01-01'
) d
JOIN fear_greed_index f
  ON f.`date` = d.trade_date
JOIN trans t
  ON t.today = f.classification
ORDER BY d.trade_date, t.probability DESC;


-- Top accounts by PnL
SELECT 
    account,
    SUM(closedPnL) AS total_pnl,
    AVG(closedPnL) AS avg_pnl_per_trade,
    COUNT(*) AS trades,
    AVG(CASE WHEN closedPnL > 0 THEN 1 ELSE 0 END) AS win_rate
FROM historical_data
GROUP BY account
ORDER BY total_pnl DESC
LIMIT 10;


-- Top coins by PnL
SELECT 
    symbol,
    SUM(closedPnL) AS total_pnl,
    AVG(closedPnL) AS avg_pnl_per_trade,
    COUNT(*) AS trades,
    AVG(CASE WHEN closedPnL > 0 THEN 1 ELSE 0 END) AS win_rate
FROM historical_data
GROUP BY symbol
ORDER BY total_pnl DESC
LIMIT 10;


-- Coin volatility
SELECT 
    symbol,
    STDDEV(closedPnL) AS pnl_volatility,
    AVG(closedPnL) AS avg_pnl,
    SUM(closedPnL) AS total_pnl,
    COUNT(*) AS trades
FROM historical_data
GROUP BY symbol
ORDER BY pnl_volatility DESC
LIMIT 10;


-- Account-level trade behavior
SELECT 
    account,
    AVG(size_usd) AS avg_size_usd,
    SUM(closedPnL) AS total_pnl
FROM historical_data
GROUP BY account
ORDER BY avg_size_usd DESC
LIMIT 10;


-- Coin × Regime analysis
SELECT 
    f.classification,
    t.symbol,
    AVG(t.closedPnL) AS avg_pnl,
    SUM(t.closedPnL) AS total_pnl,
    COUNT(*) AS trades
FROM historical_data t
JOIN fear_greed_index f
  ON DATE(t.time) = f.date
GROUP BY f.classification, t.symbol
ORDER BY f.classification, avg_pnl DESC;


-- Account consistency
SELECT 
    account,
    AVG(closedPnL) / NULLIF(STDDEV(closedPnL),0) AS pnl_consistency,
    SUM(closedPnL) AS total_pnl,
    COUNT(*) AS trades
FROM historical_data
GROUP BY account
HAVING COUNT(*) > 30   -- filter for active accounts
ORDER BY pnl_consistency DESC
LIMIT 10;


-- Account × Regime stats
SELECT 
    t.account,
    f.classification AS regime,
    COUNT(*) AS trades,
    SUM(t.closedPnL) AS total_pnl,
    AVG(t.closedPnL) AS avg_pnl_per_trade,
    AVG(CASE WHEN t.closedPnL > 0 THEN 1 ELSE 0 END) AS win_rate,
    AVG(t.size_usd) AS avg_trade_size
FROM historical_data t
JOIN fear_greed_index f
    ON DATE(t.time) = f.date
GROUP BY t.account, f.classification
ORDER BY t.account, f.classification;


-- Fear vs Greed edge score per account
SELECT 
    account,
    SUM(CASE WHEN f.classification='Fear' THEN t.closedPnL ELSE 0 END) AS pnl_in_fear,
    SUM(CASE WHEN f.classification='Greed' THEN t.closedPnL ELSE 0 END) AS pnl_in_greed,
    (SUM(CASE WHEN f.classification='Greed' THEN t.closedPnL ELSE 0 END) -
     SUM(CASE WHEN f.classification='Fear' THEN t.closedPnL ELSE 0 END)) AS edge_score
FROM historical_data t
JOIN fear_greed_index f
    ON DATE(t.time) = f.date
GROUP BY account
ORDER BY edge_score DESC;
