package com.ihealthpharm.stock.service;

import static org.junit.Assert.assertEquals;

import java.util.List;
import java.util.Map;

import javax.persistence.EntityManager;

import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.springframework.beans.BeanUtils;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.junit4.SpringRunner;
import org.springframework.transaction.annotation.Transactional;

import com.ihealthpharm.stock.dao.StockRepository;
import com.ihealthpharm.stock.model.StockModel;

/**
 * Moving one row of a batch in Edit Stock moves the whole batch, and touches
 * nothing else. Named *IT because it needs a populated database; every change
 * is rolled back.
 */
@RunWith(SpringRunner.class)
@SpringBootTest
@Transactional
public class EditStockBatchLocationIT {

	private static final String OTHER_ROWS = "from stock where ITEM_ID=? and PHARMACY_ID=? and BATCH_NO=? and STOCK_ID<>?";

	@Autowired
	private StockService stockService;

	@Autowired
	private StockRepository stockRepository;

	@Autowired
	private JdbcTemplate jdbc;

	@Autowired
	private EntityManager entityManager;

	private StockModel saved;
	private String userName;
	private Integer employeeId;
	private Integer stockId;
	private Object[] otherRows;

	/** Any batch with several rows, whose item also has other batches in stock. */
	@Before
	public void pickABatch() {
		Map<String, Object> batch = jdbc.queryForMap("select s.ITEM_ID, s.PHARMACY_ID, s.BATCH_NO, max(s.STOCK_ID) STOCK_ID "
				+ "from stock s where s.QUANTITY>0 and s.BATCH_NO<>'' and s.RACK is not null and s.SHELF is not null "
				+ "and exists (select 1 from stock o where o.ITEM_ID=s.ITEM_ID and o.BATCH_NO<>s.BATCH_NO) "
				+ "group by s.ITEM_ID, s.PHARMACY_ID, s.BATCH_NO having count(*)>1 limit 1");
		stockId = ((Number) batch.get("STOCK_ID")).intValue();
		Map<String, Object> user = jdbc.queryForMap("select USER_NM, EMPLOYEE_ID from employee_credentials "
				+ "where EMPLOYEE_ID is not null and ACTIVE_S='Y' limit 1");
		userName = (String) user.get("USER_NM");
		employeeId = ((Number) user.get("EMPLOYEE_ID")).intValue();
		otherRows = new Object[] { batch.get("ITEM_ID"), batch.get("PHARMACY_ID"), batch.get("BATCH_NO"), stockId };
	}

	@Test
	public void movingOneRowMovesTheRestOfTheBatchOnly() {
		String notLocation = "select STOCK_ID, QUANTITY, UNIT_SALE_RATE, UNIT_PURCHASE_RATE, MRP, INVOICE_NO, SUPPLIER_ID, "
				+ "EXPIRY_DT, ENTRY_TYPE, BILL_ID, PHARMACY_ID, LAST_UPDATE_TS, LAST_UPDATE_USER_ID " + OTHER_ROWS + " order by STOCK_ID";
		String otherBatches = "select STOCK_ID, RACK, SHELF from stock where ITEM_ID=? and BATCH_NO<>? order by STOCK_ID";
		List<Map<String, Object>> valuesBefore = jdbc.queryForList(notLocation, otherRows);
		List<Map<String, Object>> otherBatchesBefore = jdbc.queryForList(otherBatches, otherRows[0], otherRows[2]);

		StockModel edited = editedCopy();
		edited.setRack("TEST-RACK");
		edited.setShelf("TEST-SHELF");
		save(edited);

		assertEquals(valuesBefore.size(), atTestLocation());
		assertEquals(valuesBefore.size(), saved.getOtherLinesMoved().intValue());
		assertEquals(valuesBefore, jdbc.queryForList(notLocation, otherRows));
		assertEquals(otherBatchesBefore, jdbc.queryForList(otherBatches, otherRows[0], otherRows[2]));
	}

	@Test
	public void everyRowThatMovesIsLoggedWithItsOldLocation() {
		String locations = "select STOCK_ID, RACK, SHELF from stock where ITEM_ID=? and PHARMACY_ID=? and BATCH_NO=? order by STOCK_ID";
		Object[] batch = { otherRows[0], otherRows[1], otherRows[2] };
		List<Map<String, Object>> before = jdbc.queryForList(locations, batch);

		StockModel edited = editedCopy();
		edited.setRack("TEST-RACK");
		edited.setShelf("TEST-SHELF");
		save(edited);

		assertEquals(before, jdbc.queryForList("select STOCK_ID, OLD_RACK RACK, OLD_SHELF SHELF from stock_location_log "
				+ "where NEW_RACK='TEST-RACK' and NEW_SHELF='TEST-SHELF' and SOURCE_SCREEN='EDIT_STOCK' and CHANGED_BY=? "
				+ "and CHANGED_AT is not null and ITEM_CD is not null order by STOCK_ID", employeeId));
	}

	@Test
	public void otherRowsStayPutWhenTheLocationIsNotChanged() {
		jdbc.update("update stock set RACK='TEST-RACK', SHELF='TEST-SHELF' where ITEM_ID=? and PHARMACY_ID=? and BATCH_NO=? "
				+ "and STOCK_ID<>?", otherRows);
		int before = atTestLocation();

		StockModel edited = editedCopy();
		edited.setRemarks("remark only");
		save(edited);

		assertEquals(before, atTestLocation());
	}

	@Test
	public void rowsFollowEvenWhenTheBatchNumberIsCorrectedInTheSameEdit() {
		int others = jdbc.queryForObject("select count(*) " + OTHER_ROWS, Integer.class, otherRows);

		StockModel edited = editedCopy();
		edited.setBatchNo("TEST-BATCH");
		edited.setRack("TEST-RACK");
		edited.setShelf("TEST-SHELF");
		save(edited);

		assertEquals(others, atTestLocation());
	}

	/** A separate object, as the screen sends, not the one the session holds. */
	private StockModel editedCopy() {
		StockModel copy = new StockModel();
		BeanUtils.copyProperties(stockRepository.findById(stockId).get(), copy);
		return copy;
	}

	private void save(StockModel edited) {
		saved = stockService.updateStock(edited, userName);
		entityManager.flush();
	}

	private int atTestLocation() {
		return jdbc.queryForObject("select count(*) " + OTHER_ROWS + " and RACK='TEST-RACK' and SHELF='TEST-SHELF'",
				Integer.class, otherRows);
	}
}
