/* =====================================================================
   PROJECT 2: FMCG SALES + MARGIN ANALYTICS  (SQL Server)
   Database   : FMCGP2
   Data       : Synthetic practice dataset (01 Apr 2024 - 30 Sep 2026)
   Report date: 30 Sep 2026 (GETDATE not used)
   FY         : April - March
   Net Sales = GrossSales - DiscountAmt | Gross Margin = NetSales - COGS
   Tables     : DimDate, DimProduct, DimRoute, DimOutlet,
                FactSales, FactReturns, FactTarget
   Views      : vSalesDetail, vMonthlySales, vTargetActual (for Power BI)
   Every query below has expected check values from the data check file.
   ===================================================================== */

USE FMCGP2;
GO

/* ---------------------------------------------------------------------
   1. ROW COUNTS (data load check)
   Expected: DimDate 913 | DimProduct 22 | DimRoute 16 | DimOutlet 240
             FactSales 148,128 | FactReturns 2,963 | FactTarget 2,400
   --------------------------------------------------------------------- */
SELECT 'DimDate' AS TableName, COUNT(*) AS Rows FROM DimDate UNION ALL
SELECT 'DimProduct', COUNT(*) FROM DimProduct UNION ALL
SELECT 'DimRoute',   COUNT(*) FROM DimRoute   UNION ALL
SELECT 'DimOutlet',  COUNT(*) FROM DimOutlet  UNION ALL
SELECT 'FactSales',  COUNT(*) FROM FactSales  UNION ALL
SELECT 'FactReturns',COUNT(*) FROM FactReturns UNION ALL
SELECT 'FactTarget', COUNT(*) FROM FactTarget;

/* ---------------------------------------------------------------------
   2. BASIC TOTALS
   Expected: Distinct invoices 37,085 | NetSales 77,110,993.29
             FY25-26 NetSales 31,330,292.41
   --------------------------------------------------------------------- */
SELECT COUNT(DISTINCT InvoiceNo) AS DistinctInvoices,
       SUM(NetSales)             AS TotalNetSales
FROM FactSales;

SELECT SUM(S.NetSales) AS NetSales_FY2526
FROM FactSales S
JOIN DimDate D ON D.Date = S.InvoiceDate
WHERE D.FY = 'FY25-26';

/* ---------------------------------------------------------------------
   3. FY-WISE SUMMARY (NetSales, Gross Margin, GM%)
   Expected: FY24-25 28,349,577.68 | 4,317,121.62 | 15.23
             FY25-26 31,330,292.41 | 4,526,613.49 | 14.45
             FY26-27 17,431,123.20 | 2,225,390.57 | 12.77 (Apr-Sep 2026)
   --------------------------------------------------------------------- */
WITH FYSales AS (
    SELECT D.FY,
           SUM(S.NetSales) AS NetSales,
           SUM(S.COGS)     AS COGS
    FROM FactSales S
    JOIN DimDate D ON D.Date = S.InvoiceDate
    GROUP BY D.FY
)
SELECT FY,
       NetSales,
       NetSales - COGS AS GrossMargin,
       CAST((NetSales - COGS) * 100.0 / NULLIF(NetSales, 0) AS DECIMAL(10,2)) AS GrossMarginPct
FROM FYSales
ORDER BY FY;

/* ---------------------------------------------------------------------
   4. MONTHLY NETSALES + MoM % (LAG)
   Expected: Jul 2026 2,687,061.37 (-11.57%) | Sep 2026 2,866,230.77 (7.36%)
             30 rows
   --------------------------------------------------------------------- */
WITH MonthlySales AS (
    SELECT D.MonthStart, SUM(S.NetSales) AS NetSales
    FROM FactSales S
    JOIN DimDate D ON D.Date = S.InvoiceDate
    GROUP BY D.MonthStart
),
WithPrev AS (
    SELECT MonthStart, NetSales,
           LAG(NetSales) OVER (ORDER BY MonthStart) AS PreviousMonthSales
    FROM MonthlySales
)
SELECT MonthStart, NetSales, PreviousMonthSales,
       CAST((NetSales - PreviousMonthSales) * 100.0
            / NULLIF(PreviousMonthSales, 0) AS DECIMAL(10,2)) AS MoMPct
FROM WithPrev
ORDER BY MonthStart;

/* ---------------------------------------------------------------------
   5. RUNNING TOTAL, FY25-26 (window function)
   Expected: month 3  = 8,076,873.33  | month 6  = 15,408,757.20
             month 9  = 23,452,065.06 | month 12 = 31,330,292.41
   --------------------------------------------------------------------- */
WITH MonthlySales AS (
    SELECT D.FYMonthNo, SUM(S.NetSales) AS SalesAmount
    FROM FactSales S
    JOIN DimDate D ON D.Date = S.InvoiceDate
    WHERE D.FY = 'FY25-26'
    GROUP BY D.FYMonthNo
)
SELECT FYMonthNo, SalesAmount,
       SUM(SalesAmount) OVER (ORDER BY FYMonthNo
                              ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS RunningTotal
FROM MonthlySales
ORDER BY FYMonthNo;

/* ---------------------------------------------------------------------
   6. SKU-WISE MARGIN + RANK, FY25-26
   Expected: 22 rows. Rank 1 S004 Cow Milk 1L 3,508,549.46 (6.69%)
             Rank 2 S013 Ghee 1L 3,390,062.46 (13.38%)
             Rank 3 S003 | Rank 4 S008 | Rank 5 S001
             Lowest GM%: S005 Double Toned Milk 500ml 3.56%
   --------------------------------------------------------------------- */
WITH SkuSales AS (
    SELECT P.SKUID, P.SKUName,
           SUM(S.NetSales) AS NetSales,
           SUM(S.COGS)     AS COGS
    FROM FactSales S
    JOIN DimProduct P ON P.SKUID = S.SKUID
    JOIN DimDate D    ON D.Date = S.InvoiceDate
    WHERE D.FY = 'FY25-26'
    GROUP BY P.SKUID, P.SKUName
)
SELECT SKUID, SKUName, NetSales,
       NetSales - COGS AS GrossMargin,
       CAST((NetSales - COGS) * 100.0 / NULLIF(NetSales, 0) AS DECIMAL(10,2)) AS GrossMarginPct,
       RANK()       OVER (ORDER BY NetSales DESC) AS SalesRank,
       DENSE_RANK() OVER (ORDER BY NetSales DESC) AS DenseSalesRank
FROM SkuSales
ORDER BY SalesRank;

/* ---------------------------------------------------------------------
   7. ROUTE-WISE, FY25-26 (NetSales, GM%, Discount%, Rank)
   Expected: Rank 1  R05 Baner-Aundh 2,306,711.31 | 14.40 | 5.94
             Rank 16 R09 Nashik Road 1,357,605.63 | 15.58
             R11 Sinnar-Igatpuri GM% 10.03, Discount% 10.31
             R15 Shirur-Daund   GM% 10.75, Discount% 9.68
   --------------------------------------------------------------------- */
WITH RouteSales AS (
    SELECT R.RouteID, R.RouteName,
           SUM(S.NetSales)    AS NetSales,
           SUM(S.COGS)        AS COGS,
           SUM(S.DiscountAmt) AS DiscountAmt,
           SUM(S.GrossSales)  AS GrossSales
    FROM FactSales S
    JOIN DimRoute R ON R.RouteID = S.RouteID
    JOIN DimDate D  ON D.Date = S.InvoiceDate
    WHERE D.FY = 'FY25-26'
    GROUP BY R.RouteID, R.RouteName
)
SELECT RouteID, RouteName, NetSales,
       CAST((NetSales - COGS) * 100.0 / NULLIF(NetSales, 0)      AS DECIMAL(10,2)) AS GrossMarginPct,
       CAST(DiscountAmt * 100.0       / NULLIF(GrossSales, 0)    AS DECIMAL(10,2)) AS DiscountPct,
       RANK() OVER (ORDER BY NetSales DESC) AS NetSalesRank
FROM RouteSales
ORDER BY NetSalesRank;

/* ---------------------------------------------------------------------
   8. YTD vs LAST YEAR YTD (report date driven, no GETDATE)
   Expected: YTD 17,431,123.20 | LYYTD 15,408,757.20 | Growth 13.12
   --------------------------------------------------------------------- */
DECLARE @ReportDate DATE = '2026-09-30';
DECLARE @FYStart    DATE = DATEFROMPARTS(YEAR(DATEADD(MONTH, -3, @ReportDate)), 4, 1);

WITH YTDSales AS (
    SELECT
        SUM(CASE WHEN InvoiceDate BETWEEN @FYStart AND @ReportDate
                 THEN NetSales ELSE 0 END) AS YTD,
        SUM(CASE WHEN InvoiceDate BETWEEN DATEADD(YEAR, -1, @FYStart)
                                      AND DATEADD(YEAR, -1, @ReportDate)
                 THEN NetSales ELSE 0 END) AS LYYTD
    FROM FactSales
)
SELECT YTD, LYYTD,
       CAST((YTD - LYYTD) * 100.0 / NULLIF(LYYTD, 0) AS DECIMAL(10,2)) AS GrowthPct
FROM YTDSales;

/* ---------------------------------------------------------------------
   9. CATEGORY-WISE, FY25-26 (NetSales, GM%, Share%)
   Expected: Milk 11,648,498.83 | 5.26 | 37.18
             Ghee 5,997,730.91 | 13.30 | 19.14
             Curd & Buttermilk 5,606,095.86 | 18.62 | 17.89
             Beverages 5,097,320.91 | 26.60 | 16.27
             Paneer & Cheese 2,980,645.90 | 24.03 | 9.51
   --------------------------------------------------------------------- */
WITH CategorySales AS (
    SELECT P.Category,
           SUM(S.NetSales) AS NetSales,
           SUM(S.COGS)     AS COGS,
           SUM(SUM(S.NetSales)) OVER () AS TotalNetSales
    FROM FactSales S
    JOIN DimProduct P ON P.SKUID = S.SKUID
    JOIN DimDate D    ON D.Date = S.InvoiceDate
    WHERE D.FY = 'FY25-26'
    GROUP BY P.Category
)
SELECT Category, NetSales,
       CAST((NetSales - COGS) * 100.0 / NULLIF(NetSales, 0)      AS DECIMAL(10,2)) AS GrossMarginPct,
       CAST(NetSales * 100.0 / NULLIF(TotalNetSales, 0)          AS DECIMAL(10,2)) AS SharePct
FROM CategorySales
ORDER BY NetSales DESC;

/* ---------------------------------------------------------------------
   10. TOP SKU PER CATEGORY, FY25-26 (RANK + PARTITION BY)
   Expected: Milk S004 | Ghee S013 | Curd & Buttermilk S008
             Paneer & Cheese S015 | Beverages S018
   --------------------------------------------------------------------- */
WITH SkuSales AS (
    SELECT P.SKUID, P.SKUName, P.Category, SUM(S.NetSales) AS NetSales
    FROM FactSales S
    JOIN DimProduct P ON P.SKUID = S.SKUID
    JOIN DimDate D    ON D.Date = S.InvoiceDate
    WHERE D.FY = 'FY25-26'
    GROUP BY P.SKUID, P.SKUName, P.Category
),
Ranked AS (
    SELECT SKUID, SKUName, Category, NetSales,
           RANK() OVER (PARTITION BY Category ORDER BY NetSales DESC) AS SalesRank
    FROM SkuSales
)
SELECT SKUID, SKUName, Category, NetSales
FROM Ranked
WHERE SalesRank = 1
ORDER BY Category;

/* ---------------------------------------------------------------------
   11. RETURNS ANALYSIS (separate CTEs, no fan-out)
   Expected: Total credit 442,246.65 | Return% 0.57
             Expiry 188,619.27 | Damaged 126,892.29
             Excess stock 88,861.59 | Quality complaint 37,873.50
   --------------------------------------------------------------------- */
WITH ReturnsByReason AS (
    SELECT Reason, SUM(CreditAmt) AS CreditAmt
    FROM FactReturns
    GROUP BY Reason
),
TotalSales AS (
    SELECT SUM(NetSales) AS TotalNetSales FROM FactSales
)
SELECT R.Reason, R.CreditAmt,
       CAST(R.CreditAmt * 100.0 / NULLIF(T.TotalNetSales, 0) AS DECIMAL(10,2)) AS ReasonReturnPct
FROM ReturnsByReason R
CROSS JOIN TotalSales T
ORDER BY R.CreditAmt DESC;

SELECT SUM(CreditAmt) AS TotalCredit,
       CAST(SUM(CreditAmt) * 100.0 / (SELECT SUM(NetSales) FROM FactSales) AS DECIMAL(10,2)) AS TotalReturnPct
FROM FactReturns;

/* ---------------------------------------------------------------------
   12. TARGET vs ACTUAL BY FY (separate CTEs, different grain)
   Expected: FY24-25 29,415,300.00 | 28,349,577.68 | 96.38
             FY25-26 32,307,900.00 | 31,330,292.41 | 96.97
             FY26-27 18,186,300.00 | 17,431,123.20 | 95.85 (Apr-Sep 2026)
   --------------------------------------------------------------------- */
WITH TargetByFY AS (
    SELECT D.FY, SUM(T.TargetNetSales) AS Target
    FROM FactTarget T
    JOIN DimDate D ON T.Month = D.Date
    GROUP BY D.FY
),
ActualByFY AS (
    SELECT D.FY, SUM(S.NetSales) AS Actual
    FROM FactSales S
    JOIN DimDate D ON S.InvoiceDate = D.Date
    GROUP BY D.FY
)
SELECT T.FY, T.Target, A.Actual,
       CAST(A.Actual * 100.0 / NULLIF(T.Target, 0) AS DECIMAL(10,2)) AS AchievementPct
FROM TargetByFY T
JOIN ActualByFY A ON T.FY = A.FY
ORDER BY T.FY;

/* ---------------------------------------------------------------------
   13. THIN-MARGIN SKUs, FY26-27 YTD (GM% < 10)
   Expected: 9 rows. Lowest S005 1.57 | S018 2.25 | highest S013 7.26
   --------------------------------------------------------------------- */
WITH SkuMargin AS (
    SELECT S.SKUID, P.SKUName,
           SUM(S.NetSales) AS NetSales,
           (SUM(S.NetSales) - SUM(S.COGS)) * 100.0 / NULLIF(SUM(S.NetSales), 0) AS GrossMarginPct
    FROM FactSales S
    JOIN DimProduct P ON S.SKUID = P.SKUID
    JOIN DimDate D    ON D.Date = S.InvoiceDate
    WHERE D.FY = 'FY26-27'
    GROUP BY S.SKUID, P.SKUName
)
SELECT SKUID, SKUName, NetSales,
       CAST(GrossMarginPct AS DECIMAL(10,2)) AS GrossMarginPct
FROM SkuMargin
WHERE GrossMarginPct < 10
ORDER BY GrossMarginPct;

/* ---------------------------------------------------------------------
   14. GHEE GM% BY FY (cost rose, price lagged)
   Expected: FY24-25 17.10 | FY25-26 13.30 | FY26-27 6.99
   --------------------------------------------------------------------- */
SELECT D.FY,
       SUM(S.NetSales) AS NetSales,
       CAST((SUM(S.NetSales) - SUM(S.COGS)) * 100.0
            / NULLIF(SUM(S.NetSales), 0) AS DECIMAL(10,2)) AS GrossMarginPct
FROM FactSales S
JOIN DimProduct P ON P.SKUID = S.SKUID
JOIN DimDate D    ON D.Date = S.InvoiceDate
WHERE P.Category = 'Ghee'
GROUP BY D.FY
ORDER BY D.FY;

/* ---------------------------------------------------------------------
   15. BONUS (not yet run): ROUTE GROWTH FY25-26 vs FY24-25 (LAG)
   Expected: lowest R09 -6.89 | highest R03 21.58 (check after running)
   --------------------------------------------------------------------- */
WITH RouteFY AS (
    SELECT S.RouteID, D.FY, SUM(S.NetSales) AS NetSales
    FROM FactSales S
    JOIN DimDate D ON D.Date = S.InvoiceDate
    WHERE D.FY IN ('FY24-25', 'FY25-26')
    GROUP BY S.RouteID, D.FY
),
WithPrev AS (
    SELECT RouteID, FY, NetSales,
           LAG(NetSales) OVER (PARTITION BY RouteID ORDER BY FY) AS PrevFYNetSales
    FROM RouteFY
)
SELECT RouteID, NetSales, PrevFYNetSales,
       CAST((NetSales - PrevFYNetSales) * 100.0 / NULLIF(PrevFYNetSales, 0) AS DECIMAL(10,2)) AS GrowthPct
FROM WithPrev
WHERE FY = 'FY25-26'
ORDER BY GrowthPct;
GO

/* =====================================================================
   VIEWS FOR POWER BI
   ===================================================================== */

/* vSalesDetail: flat sales view. GM% is NOT here (build as DAX measure).
   Check: 148,128 rows | NetSales 77,110,993.29 | GrossMargin 11,069,125.68 */
CREATE OR ALTER VIEW vSalesDetail AS
SELECT S.LineID, S.InvoiceNo, S.InvoiceDate, S.RouteID, S.OutletID, S.SKUID, S.Qty,
       S.GrossSales, S.DiscountAmt, S.NetSales, S.COGS,
       S.NetSales - S.COGS AS GrossMargin,
       D.FY, D.FYMonthNo, D.FYQuarter, D.MonthStart,
       P.Category, P.SKUName, P.Brand, P.PackSize,
       R.RouteName, R.Region, R.RouteType, R.Distributor,
       O.OutletType
FROM FactSales S
JOIN DimDate    D ON S.InvoiceDate = D.Date
JOIN DimProduct P ON P.SKUID       = S.SKUID
JOIN DimRoute   R ON S.RouteID     = R.RouteID
JOIN DimOutlet  O ON O.OutletID    = S.OutletID;
GO

/* vMonthlySales. Check: 30 rows | Sep 2026 NetSales 2,866,230.77 */
CREATE OR ALTER VIEW vMonthlySales AS
SELECT MonthStart,
       SUM(NetSales)    AS NetSales,
       SUM(GrossMargin) AS GrossMargin
FROM vSalesDetail
GROUP BY MonthStart;
GO

/* vTargetActual (3-key join, no fan-out).
   Check: 2,400 rows | Target 79,909,500.00 | Actual 77,110,993.29 */
CREATE OR ALTER VIEW vTargetActual AS
WITH ActualSales AS (
    SELECT MonthStart, RouteID, Category, SUM(NetSales) AS Actual
    FROM vSalesDetail
    GROUP BY MonthStart, RouteID, Category
)
SELECT T.Month, T.RouteID, T.Category,
       T.TargetNetSales AS Target,
       A.Actual
FROM FactTarget T
LEFT JOIN ActualSales A
       ON  T.Month    = A.MonthStart
       AND T.RouteID  = A.RouteID
       AND T.Category = A.Category;
GO
