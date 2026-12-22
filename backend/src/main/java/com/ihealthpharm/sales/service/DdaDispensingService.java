package com.ihealthpharm.sales.service;

import com.ihealthpharm.sales.model.DdaDispensingModel;
import com.ihealthpharm.sales.model.SalesModel;

public interface DdaDispensingService {

	/**
	 * Checks a sale before it is saved, and refuses it when a DDA item has no
	 * patient, doctor or prescription.
	 *
	 * @return the record to save with the bill, or null when none is needed
	 */
	DdaDispensingModel checkSale(SalesModel sale);

	void save(DdaDispensingModel record, Integer billId);

	/** @return null when the bill has no DDA record */
	DdaDispensingModel findByBillId(Integer billId);

}
