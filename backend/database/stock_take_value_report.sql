-- ============================================================================
-- Stock Take Value report - stock value before and after each stock take entry
-- ============================================================================
--   mysql -u root -p ihealthpharm < backend/database/stock_take_value_report.sql
--
-- One row per stock take entry in stock_adjustment (ENTRY_TYPE 'Stock Take'):
-- quantity and purchase value before, the variance, and what was left after.
-- No new tables: it reads stock_adjustment, stock, items, supplier, employee.
--
-- WHICH COLUMN IS WHICH
--   stock_adjustment.PHYSICAL_STOCK     the quantity BEFORE the stock take
--   stock_adjustment.ADJUSTEMENT_STOCK  the quantity AFTER it
-- The names suggest the reverse; the Stock Adjustment screen saves them so,
-- and the existing STOCK TAKE report reads them the same way.
--
-- PRICE
--   UNIT_PURCHASE_RATE less PURCHASE_DISCOUNT_PERCENTAGE, without VAT: the
--   price the existing STOCK TAKE report uses, so the two agree. It is the
--   batch's price today, because stock_adjustment does not keep the price.
--
-- VARIANCE
--   After minus before: negative is a shortage, positive a surplus. (The
--   existing STOCK TAKE report shows before minus after.)
--   VARIANCE AFTER ADJ QTY is what is still unadjusted. An entry here is the
--   adjustment itself, so nothing is ever left and it is 0.
--
-- Entries saved with no quantity before or after cannot be valued. They are
-- listed with those cells empty, left out of the totals, and counted on a line
-- of their own.
--
-- Filters (all optional): ITEM_NM, FROM/TO_SYSTEM_DATE, RACK (contains),
-- ONLY_DIFFERENCES (Y leaves out entries that changed nothing).
--
-- Totals are rows of the result (ROW_KIND 'TOTAL'), so the grid, the PDF and
-- the spreadsheet all show the same figures.
--
-- Safe to run more than once: the procedure is dropped and recreated, and the
-- reports_mapping row is inserted once and then kept up to date.
-- ============================================================================

DROP PROCEDURE IF EXISTS `STOCK_TAKE_VALUE`;

DELIMITER $$
CREATE PROCEDURE `STOCK_TAKE_VALUE`(WHERECLAUSE VARCHAR(2000))
BEGIN
DECLARE NEW_WHERE_CLAUSE VARCHAR(4000) DEFAULT '';

-- The engine has already escaped the values; only its fixed text is rewritten.
SET NEW_WHERE_CLAUSE = WHERECLAUSE;
SET NEW_WHERE_CLAUSE = REPLACE(NEW_WHERE_CLAUSE, 'sa.FROM_SYSTEM_DATE', 'sa.SYSTEM_DATE');
SET NEW_WHERE_CLAUSE = REPLACE(NEW_WHERE_CLAUSE, 'sa.TO_SYSTEM_DATE', 'sa.SYSTEM_DATE');
-- A cleared item box arrives as an empty name and means every item.
SET NEW_WHERE_CLAUSE = REPLACE(NEW_WHERE_CLAUSE, 'i.ITEM_NM = "" ', '1 = 1 ');
-- The engine's LIKE is a prefix match; widened to "contains" (fridge = M FRIDGE).
SET NEW_WHERE_CLAUSE = REPLACE(NEW_WHERE_CLAUSE, 'st.RACK LIKE "', 'ifnull(st.RACK,"") LIKE "%');
SET NEW_WHERE_CLAUSE = REPLACE(NEW_WHERE_CLAUSE, 'sa.ONLY_DIFFERENCES = "Y"',
    'not (sa.PHYSICAL_STOCK <=> sa.ADJUSTEMENT_STOCK)');
SET NEW_WHERE_CLAUSE = REPLACE(NEW_WHERE_CLAUSE, 'sa.ONLY_DIFFERENCES = "N"', '1 = 1');

SET @FINAL_SQL = CONCAT('
with entries as (
  select sa.STOCK_ADJUSTMENT_ID, sa.SYSTEM_DATE, i.ITEM_NM, st.BATCH_NO, st.EXPIRY_DT,
    concat_ws(" / ", nullif(trim(st.RACK),""), nullif(trim(st.SHELF),"")) as LOCATION,
    sa.PHYSICAL_STOCK as QTY_BEFORE,
    sa.ADJUSTEMENT_STOCK as QTY_AFTER,
    sa.ADJUSTEMENT_STOCK - sa.PHYSICAL_STOCK as VARIANCE_QTY,
    ifnull(st.UNIT_PURCHASE_RATE,0) as RATE,
    1 - ifnull(st.PURCHASE_DISCOUNT_PERCENTAGE,0)/100 as LESS_DISCOUNT,
    ifnull(st.UNIT_SALE_RATE,0) as SALE_PRICE,
    trim(concat(ifnull(e.FIRST_NM,"")," ",ifnull(e.LAST_NM,""))) as ADJUSTED_BY,
    ifnull(sa.REMARKS,"") as REASON,
    ifnull(sp.SP_NAME,"") as SUPPLIER,
    ifnull(st.INVOICE_NO,"") as INVOICE_NO
  from stock_adjustment sa
  inner join stock st on st.STOCK_ID = sa.STOCK_ID
  inner join items i on i.ITEM_ID = st.ITEM_ID
  left join supplier sp on sp.SUPPLIER_ID = st.SUPPLIER_ID
  left join employee e on e.EMPLOYEE_ID = sa.LAST_UPDATE_USER_ID',
  NEW_WHERE_CLAUSE, ' and sa.ENTRY_TYPE = "Stock Take"
), valued as (
  select entries.*,
    if(VARIANCE_QTY is null, null, round(QTY_BEFORE * RATE * LESS_DISCOUNT, 2)) as VALUE_BEFORE,
    if(VARIANCE_QTY is null, null, round(QTY_AFTER * RATE * LESS_DISCOUNT, 2)) as VALUE_AFTER,
    round(VARIANCE_QTY * SALE_PRICE, 2) as VARIANCE_SALE_VALUE
  from entries
), report as (
  select 1 as SORT_GROUP, "ENTRY" as ROW_KIND, SYSTEM_DATE, STOCK_ADJUSTMENT_ID,
    date_format(SYSTEM_DATE,"%d-%m-%y") as STOCK_TAKE_DATE,
    ITEM_NM, ifnull(BATCH_NO,"") as BATCH_NO,
    ifnull(date_format(EXPIRY_DT,"%d-%m-%y"),"") as EXPIRY_DT, LOCATION,
    QTY_BEFORE, QTY_AFTER, round(RATE * LESS_DISCOUNT, 2) as UNIT_PRICE, VALUE_BEFORE,
    VARIANCE_QTY as ADJ_VARIANCE_QTY,
    round(VALUE_AFTER - VALUE_BEFORE, 2) as VARIANCE_VALUE,
    if(VARIANCE_QTY is null, null, 0) as VARIANCE_AFTER_ADJ_QTY,
    VALUE_AFTER,
    if(QTY_BEFORE > 0, round(VARIANCE_QTY * 100 / QTY_BEFORE, 1), null) as VARIANCE_PERCENT,
    VARIANCE_SALE_VALUE, ADJUSTED_BY, REASON, SUPPLIER, INVOICE_NO
  from valued
  union all
  select 2, "TOTAL", null, null, "", concat("TOTAL (", count(*), " entries)"), "", "", "",
    sum(QTY_BEFORE), sum(QTY_AFTER), null, round(sum(VALUE_BEFORE),2),
    sum(VARIANCE_QTY), round(sum(VALUE_AFTER - VALUE_BEFORE),2), 0, round(sum(VALUE_AFTER),2),
    null, round(sum(VARIANCE_SALE_VALUE),2), "", "", "", ""
  from valued where VARIANCE_QTY is not null having count(*) > 0
  union all
  select 3, "TOTAL", null, null, "", concat("SHORTAGE (", count(*), " entries)"), "", "", "",
    null, null, null, null, sum(VARIANCE_QTY), round(sum(VALUE_AFTER - VALUE_BEFORE),2), null, null,
    null, round(sum(VARIANCE_SALE_VALUE),2), "", "", "", ""
  from valued where VARIANCE_QTY < 0 having count(*) > 0
  union all
  select 4, "TOTAL", null, null, "", concat("SURPLUS (", count(*), " entries)"), "", "", "",
    null, null, null, null, sum(VARIANCE_QTY), round(sum(VALUE_AFTER - VALUE_BEFORE),2), null, null,
    null, round(sum(VARIANCE_SALE_VALUE),2), "", "", "", ""
  from valued where VARIANCE_QTY > 0 having count(*) > 0
  union all
  select 5, "TOTAL", null, null, "", concat("NOT VALUED, QTY MISSING (", count(*), " entries)"), "", "", "",
    null, null, null, null, null, null, null, null, null, null, "", "", "", ""
  from valued where VARIANCE_QTY is null having count(*) > 0
)
select * from report order by SORT_GROUP, SYSTEM_DATE, ITEM_NM, STOCK_ADJUSTMENT_ID');

PREPARE stmt FROM @FINAL_SQL;
EXECUTE stmt;
DEALLOCATE PREPARE stmt;

END$$
DELIMITER ;


-- ---------------------------------------------------------------------------
-- Register the report. Letterhead copied from the existing STOCK TAKE report.
-- Shown on Reports > Stock to whoever may see that report.
--
-- REPORT_HEADER drives the grid and the spreadsheet. Each quantity sits next to
-- its value, and "group" is the heading printed above neighbouring columns. The
-- PDF keeps that order but leaves out variance %, variance at sale price, supplier and
-- invoice, which would not fit (StockTakeValuePdf).
-- ---------------------------------------------------------------------------
SET @STVAL_INPUT = '[{"fieldName":"ITEM NAME","columnName":"ITEM_NM","type":"String","operator":"EQ","alias":"i."},{"fieldName":"FROM DATE","columnName":"FROM_SYSTEM_DATE","type":"DATE","operator":"GE","alias":"sa."},{"fieldName":"TO DATE","columnName":"TO_SYSTEM_DATE","type":"DATE","operator":"LE","alias":"sa."},{"fieldName":"RACK","columnName":"RACK","type":"String","operator":"LIKE","alias":"st."},{"fieldName":"ONLY DIFFERENCES","columnName":"ONLY_DIFFERENCES","type":"String","operator":"EQ","alias":"sa."}]';

SET @STVAL_HEADER = '[{"displayName":"DATE","columnName":"STOCK_TAKE_DATE","position":1,"group":"BATCH"},{"displayName":"ITEM NAME","columnName":"ITEM_NM","position":2,"group":"BATCH"},{"displayName":"BATCH NO","columnName":"BATCH_NO","position":3,"group":"BATCH"},{"displayName":"EXPIRY","columnName":"EXPIRY_DT","position":4,"group":"BATCH"},{"displayName":"RACK / SHELF","columnName":"LOCATION","position":5,"group":"BATCH"},{"displayName":"UNIT PURCHASE PRICE","columnName":"UNIT_PRICE","position":6,"group":"PRICE"},{"displayName":"QTY BEFORE","columnName":"QTY_BEFORE","position":7,"group":"BEFORE"},{"displayName":"STOCK VALUE BEFORE","columnName":"VALUE_BEFORE","position":8,"group":"BEFORE"},{"displayName":"ADJUSTED VARIANCE QTY","columnName":"ADJ_VARIANCE_QTY","position":9,"group":"VARIANCE"},{"displayName":"VARIANCE VALUE","columnName":"VARIANCE_VALUE","position":10,"group":"VARIANCE"},{"displayName":"VARIANCE %","columnName":"VARIANCE_PERCENT","position":11,"group":"VARIANCE"},{"displayName":"VARIANCE AT SALE PRICE","columnName":"VARIANCE_SALE_VALUE","position":12,"group":"VARIANCE"},{"displayName":"QTY AFTER","columnName":"QTY_AFTER","position":13,"group":"AFTER"},{"displayName":"AFTER ADJ PURCHASE VALUE","columnName":"VALUE_AFTER","position":14,"group":"AFTER"},{"displayName":"VARIANCE AFTER ADJ QTY","columnName":"VARIANCE_AFTER_ADJ_QTY","position":15,"group":"AFTER"},{"displayName":"ADJUSTED BY","columnName":"ADJUSTED_BY","position":16,"group":"WHO AND WHY"},{"displayName":"REASON","columnName":"REASON","position":17,"group":"WHO AND WHY"},{"displayName":"SUPPLIER","columnName":"SUPPLIER","position":18,"group":"SOURCE"},{"displayName":"INVOICE NO","columnName":"INVOICE_NO","position":19,"group":"SOURCE"}]';

INSERT INTO `reports_mapping`
  (`REPORT_CODE`, `REPORT_NAME`, `STORED_PROCEDURE_NAME`, `INPUT_PARAMETERS`, `REPORT_HEADER`,
   `REPORT_TITLE`, `HEADER_CONTENT`, `FOOTER_CONTENT`, `SHOW_VERTICAL_LINES`, `SHOW_BAR_CHARTS`)
SELECT 'STOCK_TAKE_VALUE', 'STOCK TAKE VALUE', 'STOCK_TAKE_VALUE(?)', @STVAL_INPUT, @STVAL_HEADER,
       'STOCK TAKE VALUE', r.HEADER_CONTENT, r.FOOTER_CONTENT, coalesce(r.SHOW_VERTICAL_LINES, b'1'), b'0'
FROM (SELECT 1) one
LEFT JOIN `reports_mapping` r ON r.REPORT_CODE = 'STOCK_TAKE'
WHERE NOT EXISTS (SELECT 1 FROM `reports_mapping` x WHERE x.REPORT_CODE = 'STOCK_TAKE_VALUE')
LIMIT 1;

UPDATE `reports_mapping`
   SET `REPORT_NAME` = 'STOCK TAKE VALUE',
       `STORED_PROCEDURE_NAME` = 'STOCK_TAKE_VALUE(?)',
       `INPUT_PARAMETERS` = @STVAL_INPUT,
       `REPORT_HEADER` = @STVAL_HEADER,
       `REPORT_TITLE` = 'STOCK TAKE VALUE',
       `CUSTOM_REPORT_GENERATOR` = 'com.ihealthpharm.reports.helper.StockTakeValuePdf',
       `CUSTOM_EXCEL_REPORT_GENERATOR` = 'com.ihealthpharm.reports.helper.StockTakeValueExcel'
 WHERE `REPORT_CODE` = 'STOCK_TAKE_VALUE';
