-- ============================================================================
-- Stock location log - which stock rows changed rack or shelf, and who moved them
-- ============================================================================
--   mysql -u root -p ihealthpharm < backend/database/stock_location_log.sql
--
-- Edit Stock moves every row of a batch when one row's rack or shelf changes.
-- One row is written here for each stock row moved, so a move can be traced and
-- put back. stock_history has the new rack and shelf, but not the old ones, nor
-- who moved the rows that followed.
--
-- Additive and re-runnable.
-- ============================================================================

CREATE TABLE IF NOT EXISTS `stock_location_log` (
  `STOCK_LOCATION_LOG_ID` int           NOT NULL AUTO_INCREMENT,

  `STOCK_ID`              int           NOT NULL,
  `ITEM_ID`               int           DEFAULT NULL,
  `ITEM_CD`               varchar(20)   DEFAULT NULL COMMENT 'As it was before the edit',
  `PHARMACY_ID`           int           DEFAULT NULL,
  `BATCH_NO`              varchar(20)   DEFAULT NULL COMMENT 'As it was before the edit',

  `OLD_RACK`              varchar(50)   DEFAULT NULL,
  `OLD_SHELF`             varchar(50)   DEFAULT NULL,
  `NEW_RACK`              varchar(50)   DEFAULT NULL,
  `NEW_SHELF`             varchar(50)   DEFAULT NULL,

  `CHANGED_BY`            int           DEFAULT NULL COMMENT 'employee.EMPLOYEE_ID of the signed-in user',
  `CHANGED_AT`            datetime      NOT NULL,
  `SOURCE_SCREEN`         varchar(30)   NOT NULL COMMENT 'EDIT_STOCK',

  -- audit columns, matching AuditModel
  `CREATION_TS`           timestamp     NULL DEFAULT NULL,
  `CREATION_USER_ID`      varchar(50)   DEFAULT NULL,
  `LAST_UPDATE_TS`        timestamp     NULL DEFAULT NULL,
  `LAST_UPDATE_USER_ID`   int           DEFAULT NULL,
  `AUDIT_ID`              int           DEFAULT NULL,
  `ACTIVE_S`              char(1)       DEFAULT 'Y',

  PRIMARY KEY (`STOCK_LOCATION_LOG_ID`),
  KEY `IDX_STOCK_LOCATION_LOG_STOCK` (`STOCK_ID`),
  KEY `IDX_STOCK_LOCATION_LOG_ITEM_BATCH` (`ITEM_ID`, `BATCH_NO`),
  KEY `IDX_STOCK_LOCATION_LOG_CHANGED_AT` (`CHANGED_AT`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;
