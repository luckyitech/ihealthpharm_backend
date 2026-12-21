package com.ihealthpharm.stock.service;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import java.util.Date;
import java.util.List;

import org.junit.Test;
import org.junit.runner.RunWith;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.junit4.SpringRunner;
import org.springframework.transaction.annotation.Transactional;

import com.ihealthpharm.stock.model.StockModel;

/**
 * The sales search lists the nearest expiry first across all products, on every
 * page. Named *IT because it needs a populated database; it only reads.
 */
@RunWith(SpringRunner.class)
@SpringBootTest
@Transactional(readOnly = true)
public class SalesStockSearchOrderIT {

	private static final int PAGE_SIZE = 50;

	@Autowired
	private StockService stockService;

	@Autowired
	private JdbcTemplate jdbc;

	@Test
	public void everySearchListsNearestExpiryFirst() {
		Integer pharmacyId = jdbc.queryForObject(
				"select PHARMACY_ID from stock where QUANTITY>0 group by PHARMACY_ID order by count(*) desc limit 1", Integer.class);
		for (String searchCode : new String[] { "Item Name", "Item Code", "Description", "Batch Number", "Generic Name" }) {
			assertNearestExpiryFirst(searchCode, "", pharmacyId);
		}
		assertNearestExpiryFirst("BarCode", "1", pharmacyId);
	}

	private void assertNearestExpiryFirst(String searchCode, String searchTerm, Integer pharmacyId) {
		List<StockModel> rows = stockService.findByItemAndPharmacy(searchTerm, searchCode, pharmacyId, 0, PAGE_SIZE);
		if (!"BarCode".equals(searchCode)) {
			assertFalse(searchCode + " found nothing", rows.isEmpty());
			rows.addAll(stockService.findByItemAndPharmacy(searchTerm, searchCode, pharmacyId, 1, PAGE_SIZE));
		}
		Date previous = null;
		for (StockModel row : rows) {
			Date expiry = row.getExpiryDt();
			assertTrue(searchCode + ": " + expiry + " listed after " + previous,
					previous == null || (expiry != null && !expiry.before(previous)));
			previous = expiry;
		}
		System.out.println("ORDER-CHECK " + searchCode + " rows=" + rows.size());
	}
}
