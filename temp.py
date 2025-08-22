import pandas as pd
import mysql.connector

# 🔹 Connection settings (edit with your MySQL credentials)
conn = mysql.connector.connect(
    host="localhost",       # or your MySQL server IP
    user="root",   # change this
    password="password",  # change this
    database="bitcoin"      # change this
)

# 🔹 Path to save CSVs
base_path = r"C:\Users\lenovo\OneDrive\Desktop\Bitcoin"

# 🔹 Queries and file names
queries = {
    "daily_trading_stats.csv": """
        SELECT * FROM daily_trading_stats;
    """,

    "regime_summary.csv": """
        SELECT classification,
               AVG(total_pnl) AS avg_daily_pnl,
               AVG(win_rate) AS avg_win_rate,
               AVG(long_trade_share) AS avg_long_trade_share,
               AVG(short_trade_share) AS avg_short_trade_share,
               AVG(long_usd_share) AS avg_long_usd_share,
               AVG(short_usd_share) AS avg_short_usd_share,
               AVG(avg_size_usd) AS avg_trade_size_usd
        FROM daily_trading_stats
        GROUP BY classification
        ORDER BY avg_daily_pnl DESC;
    """,

    "sentiment_transition_matrix.csv": """
        SELECT prev.classification AS from_sentiment,
               curr.classification AS to_sentiment,
               COUNT(*) AS transitions,
               COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY prev.classification) AS transition_prob
        FROM fear_greed_index curr
        JOIN fear_greed_index prev 
          ON prev.date = DATE_SUB(curr.date, INTERVAL 1 DAY)
        GROUP BY prev.classification, curr.classification
        ORDER BY prev.classification, transition_prob DESC;
    """,

    "next_day_sentiment.csv": """
        WITH trans AS (
          SELECT prev.classification AS today,
                 curr.classification AS tomorrow,
                 COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY prev.classification) AS probability
          FROM fear_greed_index curr
          JOIN fear_greed_index prev 
            ON prev.date = DATE_SUB(curr.date, INTERVAL 1 DAY)
          GROUP BY prev.classification, curr.classification
        )
        SELECT d.trade_date,
               f.classification AS today_sentiment,
               t.tomorrow AS next_day_sentiment,
               t.probability
        FROM (
            SELECT DISTINCT DATE(time) AS trade_date
            FROM historical_data
            WHERE DATE(time) >= '2024-01-01'
        ) d
        JOIN fear_greed_index f ON f.date = d.trade_date
        JOIN trans t ON t.today = f.classification
        ORDER BY d.trade_date, t.probability DESC;
    """,

    "top_accounts.csv": """
        SELECT account,
               SUM(closedPnL) AS total_pnl,
               AVG(closedPnL) AS avg_pnl_per_trade,
               COUNT(*) AS trades,
               AVG(CASE WHEN closedPnL > 0 THEN 1 ELSE 0 END) AS win_rate
        FROM historical_data
        GROUP BY account
        ORDER BY total_pnl DESC
        LIMIT 10;
    """,

    "top_coins.csv": """
        SELECT symbol,
               SUM(closedPnL) AS total_pnl,
               AVG(closedPnL) AS avg_pnl_per_trade,
               COUNT(*) AS trades,
               AVG(CASE WHEN closedPnL > 0 THEN 1 ELSE 0 END) AS win_rate
        FROM historical_data
        GROUP BY symbol
        ORDER BY total_pnl DESC
        LIMIT 10;
    """,

    "coin_volatility.csv": """
        SELECT symbol,
               STDDEV(closedPnL) AS pnl_volatility,
               AVG(closedPnL) AS avg_pnl,
               SUM(closedPnL) AS total_pnl,
               COUNT(*) AS trades
        FROM historical_data
        GROUP BY symbol
        ORDER BY pnl_volatility DESC
        LIMIT 10;
    """,

    "account_behavior.csv": """
        SELECT account,
               AVG(size_usd) AS avg_size_usd,
               SUM(closedPnL) AS total_pnl
        FROM historical_data
        GROUP BY account
        ORDER BY avg_size_usd DESC
        LIMIT 10;
    """,

    "coin_regime_analysis.csv": """
        SELECT f.classification,
               t.symbol,
               AVG(t.closedPnL) AS avg_pnl,
               SUM(t.closedPnL) AS total_pnl,
               COUNT(*) AS trades
        FROM historical_data t
        JOIN fear_greed_index f ON DATE(t.time) = f.date
        GROUP BY f.classification, t.symbol
        ORDER BY f.classification, avg_pnl DESC;
    """,

    "account_consistency.csv": """
        SELECT account,
               AVG(closedPnL) / NULLIF(STDDEV(closedPnL),0) AS pnl_consistency,
               SUM(closedPnL) AS total_pnl,
               COUNT(*) AS trades
        FROM historical_data
        GROUP BY account
        HAVING COUNT(*) > 30
        ORDER BY pnl_consistency DESC
        LIMIT 10;
    """,

    "account_regime_stats.csv": """
        SELECT t.account,
               f.classification AS regime,
               COUNT(*) AS trades,
               SUM(t.closedPnL) AS total_pnl,
               AVG(t.closedPnL) AS avg_pnl_per_trade,
               AVG(CASE WHEN t.closedPnL > 0 THEN 1 ELSE 0 END) AS win_rate,
               AVG(t.size_usd) AS avg_trade_size
        FROM historical_data t
        JOIN fear_greed_index f ON DATE(t.time) = f.date
        GROUP BY t.account, f.classification
        ORDER BY t.account, f.classification;
    """,

    "fear_greed_edge.csv": """
        SELECT account,
               SUM(CASE WHEN f.classification='Fear' THEN t.closedPnL ELSE 0 END) AS pnl_in_fear,
               SUM(CASE WHEN f.classification='Greed' THEN t.closedPnL ELSE 0 END) AS pnl_in_greed,
               (SUM(CASE WHEN f.classification='Greed' THEN t.closedPnL ELSE 0 END) -
                SUM(CASE WHEN f.classification='Fear' THEN t.closedPnL ELSE 0 END)) AS edge_score
        FROM historical_data t
        JOIN fear_greed_index f ON DATE(t.time) = f.date
        GROUP BY account
        ORDER BY edge_score DESC;
    """,

    # 🔹 Master dataset
    "master_dataset.csv": """
        SELECT 
    t.account,
    t.symbol,
    t.side,
    t.size_usd,
    t.closedPnL,
    DATE(t.time) AS trade_date,
    f.classification AS sentiment
FROM historical_data t
JOIN fear_greed_index f
  ON DATE(t.time) = f.date
ORDER BY t.time;
    """
}

# 🔹 Run queries and export
for file_name, query in queries.items():
    df = pd.read_sql(query, conn)
    out_path = f"{base_path}\\{file_name}"
    df.to_csv(out_path, index=False)
    print(f"✅ Saved: {out_path}")

conn.close()
print("🎉 All CSV exports complete, including master_dataset.csv!")
