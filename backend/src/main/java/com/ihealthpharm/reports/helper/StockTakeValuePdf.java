package com.ihealthpharm.reports.helper;

import java.io.File;
import java.io.FileOutputStream;
import java.text.DecimalFormat;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.stream.Collectors;

import org.apache.commons.lang3.exception.ExceptionUtils;
import org.springframework.stereotype.Component;
import org.springframework.util.ObjectUtils;

import com.ihealthpharm.commons.JsonUtility;
import com.ihealthpharm.reports.dto.HeaderDto;
import com.ihealthpharm.reports.model.ReportsMappingModel;
import com.itextpdf.text.BaseColor;
import com.itextpdf.text.Document;
import com.itextpdf.text.DocumentException;
import com.itextpdf.text.Element;
import com.itextpdf.text.Font;
import com.itextpdf.text.FontFactory;
import com.itextpdf.text.PageSize;
import com.itextpdf.text.Phrase;
import com.itextpdf.text.Rectangle;
import com.itextpdf.text.pdf.PdfPCell;
import com.itextpdf.text.pdf.PdfPTable;
import com.itextpdf.text.pdf.PdfWriter;

import lombok.extern.slf4j.Slf4j;

/**
 * The Stock Take Value print: landscape, because the report has more columns
 * than a portrait page can show. Only the columns in WIDTHS are printed; the
 * rest (variance %, sale price, supplier, invoice) are in the grid and the
 * spreadsheet. The totals are rows of the data, printed in bold.
 */
@Component
@Slf4j
public class StockTakeValuePdf extends ReportsPDFUtility {

	private static final Font TOTAL_FONT = FontFactory.getFont(Font.FontFamily.HELVETICA.toString(), 7, Font.BOLD);

	private static final List<String> QUANTITIES = Arrays.asList("QTY_BEFORE", "ADJ_VARIANCE_QTY",
			"VARIANCE_AFTER_ADJ_QTY", "QTY_AFTER");
	private static final List<String> AMOUNTS = Arrays.asList("UNIT_PRICE", "VALUE_BEFORE", "VARIANCE_VALUE",
			"VALUE_AFTER");

	/** Printed columns and their share of the page width. */
	private static final Map<String, Float> WIDTHS = new LinkedHashMap<>();
	static {
		WIDTHS.put("STOCK_TAKE_DATE", 38f);
		WIDTHS.put("ITEM_NM", 130f);
		WIDTHS.put("BATCH_NO", 50f);
		WIDTHS.put("EXPIRY_DT", 38f);
		WIDTHS.put("LOCATION", 48f);
		WIDTHS.put("QTY_BEFORE", 38f);
		WIDTHS.put("UNIT_PRICE", 48f);
		WIDTHS.put("VALUE_BEFORE", 58f);
		WIDTHS.put("ADJ_VARIANCE_QTY", 46f);
		WIDTHS.put("VARIANCE_VALUE", 56f);
		WIDTHS.put("VARIANCE_AFTER_ADJ_QTY", 48f);
		WIDTHS.put("QTY_AFTER", 38f);
		WIDTHS.put("VALUE_AFTER", 58f);
		WIDTHS.put("ADJUSTED_BY", 52f);
		WIDTHS.put("REASON", 72f);
	}

	@Override
	public Document generateReport(List<Map<String, Object>> responseList, ReportsMappingModel model,
			File responseFile, String inputJson) {

		Document document = new Document(PageSize.A4.rotate(), 25, 25, 150, 36);
		try {
			PdfWriter writer = PdfWriter.getInstance(document, new FileOutputStream(responseFile));
			writer.setPageEvent(new HeaderFooterPageEvent(model));
			document.open();
			if (ObjectUtils.isEmpty(responseList))
				addMessage(document, "No data Found");
			else
				createTable(document, model, responseList);
		} catch (Exception e) {
			log.error(ExceptionUtils.getStackTrace(e));
			try {
				addMessage(document, ExceptionUtils.getMessage(e));
			} catch (DocumentException e1) {
				log.error(ExceptionUtils.getMessage(e1));
			}
		} finally {
			document.close();
		}
		return document;
	}

	@Override
	public void createTable(Document document, ReportsMappingModel model, List<Map<String, Object>> responseList)
			throws DocumentException {
		List<HeaderDto> allHeaders = JsonUtility.jsonToList(model.getReportHeader(), HeaderDto.class);
		List<HeaderDto> headers = allHeaders.stream()
				.filter(header -> WIDTHS.containsKey(header.getColumnName())).collect(Collectors.toList());

		PdfPTable table = new PdfPTable(headers.size());
		float[] widths = new float[headers.size()];
		for (int i = 0; i < widths.length; i++)
			widths[i] = WIDTHS.get(headers.get(i).getColumnName());
		table.setWidths(widths);
		table.setWidthPercentage(100);

		addGroupHeadings(table, headers);
		for (HeaderDto header : headers)
			table.addCell(cell(model, header.getColumnName(), header.getDisplayName(), headerFont));
		table.setHeaderRows(2);

		for (Map<String, Object> row : responseList) {
			Font font = "TOTAL".equals(row.get("ROW_KIND")) ? TOTAL_FONT : title06;
			for (HeaderDto header : headers)
				table.addCell(cell(model, header.getColumnName(),
						format(header.getColumnName(), row.get(header.getColumnName())), font));
		}
		document.add(table);
	}

	/** One centred heading over each run of columns in the same group. */
	private void addGroupHeadings(PdfPTable table, List<HeaderDto> headers) {
		int start = 0;
		while (start < headers.size()) {
			String group = headers.get(start).getGroup();
			int end = start + 1;
			while (end < headers.size() && Objects.equals(group, headers.get(end).getGroup()))
				end++;
			PdfPCell heading = new PdfPCell(new Phrase(Objects.toString(group, ""), headerFont));
			heading.setColspan(end - start);
			heading.setHorizontalAlignment(Element.ALIGN_CENTER);
			heading.setBackgroundColor(BaseColor.LIGHT_GRAY);
			heading.setBorderColor(BaseColor.WHITE);
			heading.setPaddingBottom(4);
			table.addCell(heading);
			start = end;
		}
	}

	private PdfPCell cell(ReportsMappingModel model, String column, String text, Font font) {
		PdfPCell cell = new PdfPCell(new Phrase(text, font));
		boolean number = QUANTITIES.contains(column) || AMOUNTS.contains(column);
		cell.setHorizontalAlignment(number ? Element.ALIGN_RIGHT : Element.ALIGN_LEFT);
		if (!model.isShowVerticalLines())
			cell.setBorder(Rectangle.BOTTOM);
		return cell;
	}

	/** Amounts to the cent with thousands separators; nothing for an empty cell. */
	private String format(String column, Object value) {
		if (value == null)
			return "";
		if (value instanceof Number && AMOUNTS.contains(column))
			return new DecimalFormat("#,##0.00").format(value);
		if (value instanceof Number && QUANTITIES.contains(column))
			return new DecimalFormat("#,##0").format(value);
		return String.valueOf(value);
	}

}
