-- ============================================================================
-- DDA dispensing - who a controlled (DDA) drug was dispensed to
-- ============================================================================
--   mysql -u root -p ihealthpharm < backend/database/dda_dispensing.sql
--
-- One row per bill that dispenses a DDA item. A DDA item is one whose Schedule
-- Category is X (schedule_category_code) on the item screen. The cashier enters
-- the patient and the prescribing doctor, and confirms the prescription was
-- received for the DDA file.
--
-- Additive and re-runnable.
-- ============================================================================

CREATE TABLE IF NOT EXISTS `dda_dispensing` (
  `DDA_DISPENSING_ID`     int           NOT NULL AUTO_INCREMENT,

  `BILL_ID`               int           NOT NULL COMMENT 'sales.BILL_ID',
  `PATIENT_NAME`          varchar(100)  NOT NULL,
  `DOCTOR_NAME`           varchar(100)  NOT NULL COMMENT 'who wrote the prescription',
  `PRESCRIPTION_RECEIVED` tinyint(1)    NOT NULL COMMENT '1 = confirmed by the cashier',
  `CONFIRMED_BY`          int           DEFAULT NULL COMMENT 'employee.EMPLOYEE_ID on the sale',

  -- audit columns, matching AuditModel; CREATION_TS is when it was confirmed
  `CREATION_TS`           timestamp     NULL DEFAULT NULL,
  `CREATION_USER_ID`      varchar(50)   DEFAULT NULL,
  `LAST_UPDATE_TS`        timestamp     NULL DEFAULT NULL,
  `LAST_UPDATE_USER_ID`   int           DEFAULT NULL,

  PRIMARY KEY (`DDA_DISPENSING_ID`),
  UNIQUE KEY `UQ_DDA_DISPENSING_BILL` (`BILL_ID`),
  KEY `IDX_DDA_DISPENSING_CREATION_TS` (`CREATION_TS`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;
