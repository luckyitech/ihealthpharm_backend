-- UNDO of dda_items_2026.sql: puts back the value each item had before it.

SET SQL_SAFE_UPDATES = 0;
START TRANSACTION;

UPDATE items i JOIN items_dda_backup b ON b.ITEM_ID = i.ITEM_ID
SET i.SCHEDULE_CATEGORY_CODE_ID = b.OLD_SCHEDULE_CATEGORY_CODE_ID
WHERE i.SCHEDULE_CATEGORY_CODE_ID = 2;
SELECT 'ITEMS PUT BACK' AS step, ROW_COUNT() AS items_changed;

DELETE FROM items_dda_backup;
COMMIT;
