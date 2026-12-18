package com.ihealthpharm.reports.helper;

import java.io.File;
import java.util.List;
import java.util.Map;
import java.util.Objects;

import org.apache.poi.ss.usermodel.BorderStyle;
import org.apache.poi.ss.usermodel.CellStyle;
import org.apache.poi.ss.usermodel.FillPatternType;
import org.apache.poi.ss.usermodel.Font;
import org.apache.poi.ss.usermodel.HorizontalAlignment;
import org.apache.poi.ss.usermodel.IndexedColors;
import org.apache.poi.ss.usermodel.Row;
import org.apache.poi.ss.util.CellRangeAddress;
import org.apache.poi.xssf.streaming.SXSSFSheet;
import org.apache.poi.xssf.streaming.SXSSFWorkbook;
import org.springframework.stereotype.Component;

import com.ihealthpharm.commons.JsonUtility;
import com.ihealthpharm.reports.dto.HeaderDto;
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

	/** The letterhead, then a row of group headings above the column names. */
	@Override
	public int setHeader(SXSSFWorkbook workbook, SXSSFSheet sheet, ReportsMappingModel model) {
		int rowNum = super.setHeader(workbook, sheet, model);

		Font font = workbook.createFont();
		font.setBold(true);
		CellStyle style = workbook.createCellStyle();
		style.setFont(font);
		style.setAlignment(HorizontalAlignment.CENTER);
		style.setFillForegroundColor(IndexedColors.GREY_25_PERCENT.getIndex());
		style.setFillPattern(FillPatternType.SOLID_FOREGROUND);
		style.setBorderLeft(BorderStyle.THIN);
		style.setBorderRight(BorderStyle.THIN);

		List<HeaderDto> headers = JsonUtility.jsonToList(model.getReportHeader(), HeaderDto.class);
		Row row = sheet.createRow(rowNum);
		int start = 0;
		while (start < headers.size()) {
			String group = headers.get(start).getGroup();
			int end = start;
			while (end < headers.size() && Objects.equals(group, headers.get(end).getGroup())) {
				row.createCell(end).setCellStyle(style);
				end++;
			}
			row.getCell(start).setCellValue(Objects.toString(group, ""));
			if (end - start > 1)
				sheet.addMergedRegion(new CellRangeAddress(rowNum, rowNum, start, end - 1));
			start = end;
		}
		return rowNum + 1;
	}

}
