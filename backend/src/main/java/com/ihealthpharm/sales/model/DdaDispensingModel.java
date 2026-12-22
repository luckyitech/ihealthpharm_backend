package com.ihealthpharm.sales.model;

import javax.persistence.Column;
import javax.persistence.Entity;
import javax.persistence.GeneratedValue;
import javax.persistence.GenerationType;
import javax.persistence.Id;

import com.ihealthpharm.masters.model.AuditModel;

import lombok.Data;
import lombok.EqualsAndHashCode;

/** Who the DDA items on a bill were dispensed to, who prescribed them, and that the prescription was received. */
@Entity(name = "dda_dispensing")
@Data
@EqualsAndHashCode(of = "ddaDispensingId", callSuper = false)
public class DdaDispensingModel extends AuditModel {

	private static final long serialVersionUID = 1L;

	public static final int NAME_LENGTH = 100;

	@Id
	@GeneratedValue(strategy = GenerationType.IDENTITY)
	@Column(name = "DDA_DISPENSING_ID")
	private Integer ddaDispensingId;

	@Column(name = "BILL_ID")
	private Integer billId;

	@Column(name = "PATIENT_NAME", length = NAME_LENGTH)
	private String patientName;

	/** The doctor who wrote the prescription. */
	@Column(name = "DOCTOR_NAME", length = NAME_LENGTH)
	private String doctorName;

	/** The cashier confirmed the prescription was received for the DDA file. */
	@Column(name = "PRESCRIPTION_RECEIVED")
	private Boolean prescriptionReceived;

	/** Employee id on the sale. */
	@Column(name = "CONFIRMED_BY")
	private Integer confirmedBy;
}
