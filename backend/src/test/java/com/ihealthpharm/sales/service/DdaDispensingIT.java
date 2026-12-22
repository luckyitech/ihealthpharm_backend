package com.ihealthpharm.sales.service;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import java.util.Collections;

import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.junit4.SpringRunner;
import org.springframework.transaction.annotation.Transactional;

import com.ihealthpharm.exception.IHealthPharmException;
import com.ihealthpharm.masters.model.EmployeeModel;
import com.ihealthpharm.sales.model.DdaDispensingModel;
import com.ihealthpharm.sales.model.SalesModel;

/**
 * A sale with a DDA item needs the patient, the doctor and the prescription. Named *IT
 * because it needs a populated database; every change is rolled back.
 */
@RunWith(SpringRunner.class)
@SpringBootTest
@Transactional
public class DdaDispensingIT {

	@Autowired
	private SalesService salesService;

	@Autowired
	private DdaDispensingService ddaDispensingService;

	@Autowired
	private JdbcTemplate jdbc;

	private Integer ddaItem;
	private Integer otherItem;
	private Integer employeeId;

	@Before
	public void pickItems() {
		String item = "select max(i.ITEM_ID) from items i join schedule_category_code c "
				+ "on c.SCHEDULE_CATEGORY_CODE_ID=i.SCHEDULE_CATEGORY_CODE_ID where ";
		ddaItem = jdbc.queryForObject(item + "c.SCHEDULE_CATEGORY_CODE='X'", Integer.class);
		otherItem = jdbc.queryForObject(item + "c.SCHEDULE_CATEGORY_CODE is null", Integer.class);
		employeeId = jdbc.queryForObject("select max(EMPLOYEE_ID) from employee", Integer.class);
	}

	@Test
	public void savesTheDetailsWithTheSale() {
		SalesModel saved = salesService.saveSalesData(sale("Paid", ddaItem, details(" Jane Doe ", " Dr Otieno ", true)));

		DdaDispensingModel record = ddaDispensingService.findByBillId(saved.getBillId());
		assertEquals("Jane Doe", record.getPatientName());
		assertEquals("Dr Otieno", record.getDoctorName());
		assertTrue(record.getPrescriptionReceived());
		assertEquals(employeeId, record.getConfirmedBy());
	}

	@Test
	public void refusesADdaSaleWithAnyDetailMissing() {
		assertRefused(null);
		assertRefused(details("  ", "Dr Otieno", true));
		assertRefused(details("Jane Doe", "  ", true));
		assertRefused(details("Jane Doe", null, true));
		assertRefused(details("Jane Doe", "Dr Otieno", false));
		assertRefused(details("Jane Doe", "Dr Otieno", null));
	}

	@Test
	public void otherSalesNeedNoDetails() {
		SalesModel saved = salesService.saveSalesData(sale("Paid", otherItem, null));
		assertNull(ddaDispensingService.findByBillId(saved.getBillId()));
	}

	@Test
	public void aDummyBillNeedsDetailsOnlyOnceItIsSold() {
		SalesModel dummy = salesService.saveSalesData(sale("Dummy Bill", ddaItem, null));
		assertNull(ddaDispensingService.findByBillId(dummy.getBillId()));

		SalesModel sold = sale("Paid", ddaItem, details("Jane Doe", "Dr Otieno", true));
		sold.setBillId(dummy.getBillId());
		salesService.saveSalesData(sold);
		assertEquals("Jane Doe", ddaDispensingService.findByBillId(dummy.getBillId()).getPatientName());
	}

	@Test
	public void editingABillKeepsItsFirstRecord() {
		SalesModel saved = salesService.saveSalesData(sale("Pending", ddaItem, details("Jane Doe", "Dr Otieno", true)));
		SalesModel edited = sale("Paid", ddaItem, null);
		edited.setBillId(saved.getBillId());
		salesService.saveSalesData(edited);
		assertEquals("Jane Doe", ddaDispensingService.findByBillId(saved.getBillId()).getPatientName());
	}

	private void assertRefused(DdaDispensingModel details) {
		try {
			salesService.saveSalesData(sale("Paid", ddaItem, details));
			fail("the sale should have been refused");
		} catch (IHealthPharmException refused) {
			assertEquals(HttpStatus.BAD_REQUEST, refused.getStatus());
		}
	}

	private SalesModel sale(String paymentStatus, Integer itemId, DdaDispensingModel details) {
		EmployeeModel employee = new EmployeeModel();
		employee.setEmployeeId(employeeId);
		SalesModel sale = new SalesModel();
		sale.setPaymentStatus(paymentStatus);
		sale.setEmployeeModel(employee);
		sale.setItemIds(Collections.singletonList(itemId));
		sale.setDdaDispensing(details);
		return sale;
	}

	private DdaDispensingModel details(String patientName, String doctorName, Boolean prescriptionReceived) {
		DdaDispensingModel details = new DdaDispensingModel();
		details.setPatientName(patientName);
		details.setDoctorName(doctorName);
		details.setPrescriptionReceived(prescriptionReceived);
		return details;
	}
}
