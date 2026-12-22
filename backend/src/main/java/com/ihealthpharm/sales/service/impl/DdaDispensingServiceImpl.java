package com.ihealthpharm.sales.service.impl;

import java.util.Arrays;
import java.util.List;

import org.apache.commons.lang3.StringUtils;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;

import com.ihealthpharm.exception.IHealthPharmException;
import com.ihealthpharm.masters.dao.ItemsRepository;
import com.ihealthpharm.masters.model.ScheduleCodeModel;
import com.ihealthpharm.sales.dao.DdaDispensingRepository;
import com.ihealthpharm.sales.model.DdaDispensingModel;
import com.ihealthpharm.sales.model.SalesModel;
import com.ihealthpharm.sales.service.DdaDispensingService;

@Service
public class DdaDispensingServiceImpl implements DdaDispensingService {

	static final String DETAILS_REQUIRED = "This bill has a DDA drug. Enter the patient name and the "
			+ "doctor's name, and confirm the prescription was received.";

	/** Nothing leaves the pharmacy on these bills. */
	private static final List<String> NOT_DISPENSED = Arrays.asList("Dummy Bill", "Cancel");

	@Autowired
	private DdaDispensingRepository ddaDispensingRepository;

	@Autowired
	private ItemsRepository itemsRepository;

	@Override
	public DdaDispensingModel checkSale(SalesModel sale) {
		if (NOT_DISPENSED.contains(sale.getPaymentStatus()) || !hasDdaItem(sale.getItemIds())
				|| findByBillId(sale.getBillId()) != null) {
			return null;
		}
		DdaDispensingModel details = sale.getDdaDispensing();
		if (details == null || StringUtils.isBlank(details.getPatientName())
				|| StringUtils.isBlank(details.getDoctorName())
				|| !Boolean.TRUE.equals(details.getPrescriptionReceived())) {
			throw new IHealthPharmException(DETAILS_REQUIRED, HttpStatus.BAD_REQUEST);
		}
		DdaDispensingModel record = new DdaDispensingModel();
		record.setPatientName(cleanName(details.getPatientName()));
		record.setDoctorName(cleanName(details.getDoctorName()));
		record.setPrescriptionReceived(true);
		if (sale.getEmployeeModel() != null) {
			record.setConfirmedBy(sale.getEmployeeModel().getEmployeeId());
		}
		return record;
	}

	@Override
	public void save(DdaDispensingModel record, Integer billId) {
		record.setBillId(billId);
		ddaDispensingRepository.save(record);
	}

	private static String cleanName(String name) {
		return StringUtils.left(name.trim(), DdaDispensingModel.NAME_LENGTH);
	}

	private boolean hasDdaItem(List<Integer> itemIds) {
		return itemIds != null && !itemIds.isEmpty()
				&& itemsRepository.countByScheduleCode(itemIds, ScheduleCodeModel.DDA_CODE) > 0;
	}

	@Override
	public DdaDispensingModel findByBillId(Integer billId) {
		return ddaDispensingRepository.findByBillId(billId);
	}

}
