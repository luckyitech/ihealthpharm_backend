package com.ihealthpharm.stock.helper;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Configuration;

import lombok.Data;

@Data
@Configuration
public class StockHelper {

	/*Stock Messages*/
	
	@Value("${stock.save.response}")
	public String saveStockMessage;
	
	@Value("${stock.update.response}")
	public String updateStockMessage;
	
	@Value("${stock.delete.response}")
	public String deleteStockMessage;
	
	@Value("${stock.retrieve.response}")
	public String retrieveStockMessage;
	
	@Value("${stock.not.found.response}")
	public String notFoundStockMessage;
	
	// Defaulted: a server runs from its own properties file, which may not have this line yet.
	@Value("${stock.update.location.response:Stock updated. {0} other line(s) of this batch moved to the same rack and shelf}")
	public String updateStockLocationMessage;

	/** The usual message, or one saying how many other lines moved, when some did. */
	public String getUpdateStockMessage(Integer otherLinesMoved) {
		return otherLinesMoved == null || otherLinesMoved == 0 ? updateStockMessage
				: updateStockLocationMessage.replace("{0}", otherLinesMoved.toString());
	}

	/*Stock Adjustment*/
	
	@Value("${stockadjustment.update.response}")
	public String updateStockAdjustmentMessage;
	
	@Value("${stockadjustment.retrieve.response}")
	public String retrieveStockAdjustmentMessage;
	 
	@Value("${stockadjustment.not.found.response}")
	public String notFoundStockAdjustMessage;
	
	
}
