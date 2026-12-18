package com.ihealthpharm.reports.helper;

import java.io.File;
import java.util.List;
import java.util.Map;

import org.springframework.stereotype.Component;

import com.ihealthpharm.reports.model.ReportsMappingModel;

/**
 * The Stock Take Value spreadsheet: the standard one, with every column of the
 * report. Cells with nothing to show (a total has no unit price) are left
 * empty, where the standard spreadsheet would print the word "null".
 */
@Component
public class StockTakeValueExcel extends ReportsExcelUtility {

	@Override
	public void generateReport(List<Map<String, Object>> responseList, ReportsMappingModel model, File responseFile,
			String inputJson) {
		responseList.forEach(row -> row.replaceAll((column, value) -> value == null ? "" : value));
		super.generateReport(responseList, model, responseFile, inputJson);
	}

}
