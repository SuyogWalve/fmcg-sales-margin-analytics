# FMCG Sales and Margin Analytics

SQL Server project on a synthetic practice dataset (Apr 2024 - Sep 2026, FY = Apr-Mar).
Report date: 30 Sep 2026.

## Data model
4 dimension tables (Date, Product, Route, Outlet) and 3 fact tables (Sales, Returns, Target).
3 reporting views for Power BI: vSalesDetail, vMonthlySales, vTargetActual.

## SQL skills shown
CTEs, window functions (RANK, DENSE_RANK, LAG, running total), YTD vs last-year YTD,
PARTITION BY, fan-out handling with separate CTEs, NULLIF-safe percentages.

## Key findings
- Ghee gross margin fell from 17.10% (FY24-25) to 13.30% (FY25-26) and 6.99% (FY26-27 YTD).
- Top SKU by sales (Cow Milk 1L) has a margin of only 6.69%.
- Three rural routes give higher discounts; Sinnar-Igatpuri has the lowest margin (10.03%).
- Target achievement was 95.85% - 96.97% across the three years.
- Only Nashik Road declined in FY25-26 (-6.89%).

## Files
- Project2_SQL.sql: all queries and views, with expected check values.
- Power BI dashboard: coming soon
