package com.ihealthpharm.stock.model;

import java.util.Date;

import javax.persistence.Column;
import javax.persistence.Entity;
import javax.persistence.GeneratedValue;
import javax.persistence.GenerationType;
import javax.persistence.Id;

import com.ihealthpharm.masters.model.AuditModel;

import lombok.Data;
import lombok.EqualsAndHashCode;

/** One stock row's move from one rack and shelf to another. */
@Entity(name = "stock_location_log")
@Data
@EqualsAndHashCode(of = "stockLocationLogId", callSuper = false)
public class StockLocationLogModel extends AuditModel {

	private static final long serialVersionUID = 1L;

	public static final String SOURCE_EDIT_STOCK = "EDIT_STOCK";

	@Id
	@GeneratedValue(strategy = GenerationType.IDENTITY)
	@Column(name = "STOCK_LOCATION_LOG_ID")
	private Integer stockLocationLogId;

	@Column(name = "STOCK_ID")
	private Integer stockId;

	@Column(name = "ITEM_ID")
	private Integer itemId;

	@Column(name = "ITEM_CD", length = 20)
	private String itemCode;

	@Column(name = "PHARMACY_ID")
	private Integer pharmacyId;

	/** The batch number before the edit, which the other rows of the batch still carry. */
	@Column(name = "BATCH_NO", length = 20)
	private String batchNo;

	@Column(name = "OLD_RACK", length = 50)
	private String oldRack;

	@Column(name = "OLD_SHELF", length = 50)
	private String oldShelf;

	@Column(name = "NEW_RACK", length = 50)
	private String newRack;

	@Column(name = "NEW_SHELF", length = 50)
	private String newShelf;

	/** Employee id of the signed-in user. */
	@Column(name = "CHANGED_BY")
	private Integer changedBy;

	@Column(name = "CHANGED_AT")
	private Date changedAt;

	@Column(name = "SOURCE_SCREEN", length = 30)
	private String sourceScreen;

	@Column(name = "AUDIT_ID")
	private Integer auditId;

	@Column(name = "ACTIVE_S", length = 1)
	private Character activeS;
}
