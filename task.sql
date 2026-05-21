
-- если account_in_sum отличается от account_out_sum предыдущего дня, то корректным считаем account_out_sum предыдущего дня
WITH prev_out AS (
    SELECT account_rk,
           effective_date,
           account_in_sum,
           account_out_sum,
           LAG(account_out_sum) OVER (PARTITION BY account_rk ORDER BY effective_date) AS prev_out_sum
    FROM rd.account_balance
)
SELECT account_rk,
       effective_date,
       account_in_sum AS old_account_in_sum,
       prev_out_sum AS previous_account_out_sum,
       CASE 
           WHEN prev_out_sum IS NULL THEN account_in_sum   -- для первой записи оставляем как есть
           WHEN account_in_sum IS DISTINCT FROM prev_out_sum THEN prev_out_sum
           ELSE account_in_sum
       END AS correct_account_in_sum
FROM prev_out
ORDER BY account_rk, effective_date;

-- если account_out_sum отличается от account_in_sum следующего дня, то корректным считаем account_in_sum следующего дня

WITH next_in AS (
    SELECT account_rk,
           effective_date,
           account_in_sum,
           account_out_sum,
           LEAD(account_in_sum) OVER (PARTITION BY account_rk ORDER BY effective_date) AS next_in_sum
    FROM rd.account_balance
)
SELECT account_rk,
       effective_date,
       account_out_sum AS old_account_out_sum,
       next_in_sum AS next_account_in_sum,
       CASE 
           WHEN next_in_sum IS NULL THEN account_out_sum   -- для последней записи оставляем как есть
           WHEN account_out_sum IS DISTINCT FROM next_in_sum THEN next_in_sum
           ELSE account_out_sum
       END AS correct_account_out_sum
FROM next_in
ORDER BY account_rk, effective_date;

-- запрос корректировки 

WITH prev_out AS (
    SELECT account_rk,
           effective_date,
           LAG(account_out_sum) OVER (PARTITION BY account_rk ORDER BY effective_date) AS prev_out_sum
    FROM rd.account_balance
)
UPDATE rd.account_balance ab
SET account_in_sum = p.prev_out_sum
FROM prev_out p
WHERE ab.account_rk = p.account_rk
  AND ab.effective_date = p.effective_date
  AND ab.account_in_sum IS DISTINCT FROM p.prev_out_sum
  AND p.prev_out_sum IS NOT NULL;   
  
-- процедура обновления 

CREATE OR REPLACE PROCEDURE refresh_account_balance_turnover()
LANGUAGE plpgsql AS $$
BEGIN
    TRUNCATE dm.account_balance_turnover;
    INSERT INTO dm.account_balance_turnover
    SELECT a.account_rk,
           COALESCE(dc.currency_name, '-1'::TEXT) AS currency_name,
           a.department_rk,
           ab.effective_date,
           ab.account_in_sum,
           ab.account_out_sum
    FROM rd.account a
    LEFT JOIN rd.account_balance ab ON a.account_rk = ab.account_rk
    LEFT JOIN dm.dict_currency dc ON a.currency_cd = dc.currency_cd;
END;
$$;

CALL refresh_account_balance_turnover();


-- проверка согласованности: account_in_sum каждого дня = account_out_sum предыдущего дня
WITH prev_out AS (
    SELECT account_rk, 
           effective_date,
           account_in_sum,
           account_out_sum,
           LAG(account_out_sum) OVER (PARTITION BY account_rk ORDER BY effective_date) AS prev_out_sum
    FROM rd.account_balance
)
SELECT account_rk, 
       effective_date, 
       account_in_sum, 
       account_out_sum,
       CASE 
           WHEN prev_out_sum IS NULL THEN 'ПЕРВАЯ ЗАПИСЬ' 
           WHEN account_in_sum IS NOT DISTINCT FROM prev_out_sum THEN 'ОК' 
           ELSE 'РАСХОЖДЕНИЕ' 
       END AS status
FROM prev_out
ORDER BY account_rk, effective_date;