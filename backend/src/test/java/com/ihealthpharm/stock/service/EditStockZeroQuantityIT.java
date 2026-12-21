package com.ihealthpharm.stock.service;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import java.util.List;

import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.junit4.SpringRunner;
import org.springframework.transaction.annotation.Transactional;

import com.ihealthpharm.stock.model.StockModel;

/**
 * Edit Stock leaves out zero-quantity rows unless they are asked for, in the
 * list and in the row count. Named *IT because it needs a populated database;
 * it only reads.
 */
@RunWith(SpringRunner.class)
@SpringBootTest
@Transactional(readOnly = true)
public class EditStockZeroQuantityIT {

	private static final String[] SEARCH_CODES = { "Item Name", "Item Code", "Description", "Batch Number", "Generic Name", "BarCode" };

	@Autowired
	private StockService stockService;

	@Autowired
	private JdbcTemplate jdbc;

	private Integer pharmacyId;

	@Before
	public void pickThePharmacy() {
		pharmacyId = jdbc.queryForObject("select PHARMACY_ID from stock group by PHARMACY_ID order by count(*) desc limit 1", Integer.class);
	}

	@Test
	public void zeroRowsAreCountedOnlyWhenAskedFor() {
		for (String searchCode : SEARCH_CODES) {
			int all = count(searchCode, true);
			int notZero = count(searchCode, false);
			System.out.println("ZERO-CHECK " + searchCode + " all=" + all + " notZero=" + notZero);
			assertTrue(searchCode, notZero <= all);
		}
		assertEquals(rowsInDatabase(""), count("Batch Number", true));
		assertEquals(rowsInDatabase(" and QUANTITY<>0"), count("Batch Number", false));
	}

	@Test
	public void zeroRowsAreListedOnlyWhenAskedFor() {
		for (String searchCode : SEARCH_CODES) {
			assertFalse(searchCode, hasZeroRow(list(searchCode, false)));
		}
		assertTrue(hasZeroRow(list("Item Name", true)));
	}

	private int count(String searchCode, boolean includeZero) {
		return stockService.findByItemAndPharmacyCountInEditStock(searchTerm(searchCode), searchCode, pharmacyId, includeZero);
	}

	private List<StockModel> list(String searchCode, boolean includeZero) {
		return stockService.findByItemAndPharmacyInEditStock(searchTerm(searchCode), searchCode, pharmacyId, includeZero, 0, 200);
	}

	/** The barcode list is not paged, so it is searched by a longer term to keep it short. */
	private String searchTerm(String searchCode) {
		return "BarCode".equals(searchCode) ? "123" : "";
	}

	private boolean hasZeroRow(List<StockModel> rows) {
		return rows.stream().anyMatch(row -> row.getQuantity() == null || row.getQuantity() == 0);
	}

	private int rowsInDatabase(String condition) {
		return jdbc.queryForObject("select count(*) from stock where BATCH_NO is not null and PHARMACY_ID=?" + condition, Integer.class, pharmacyId);
	}
}
