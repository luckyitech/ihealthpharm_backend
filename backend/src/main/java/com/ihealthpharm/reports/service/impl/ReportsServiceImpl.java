package com.ihealthpharm.reports.service.impl;

import java.io.File;
import java.math.BigDecimal;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.math.RoundingMode;
import java.util.LinkedHashMap;
import java.util.Set;
import java.util.HashSet;
import java.util.Collection;
import java.util.Date;
import java.util.List;
import java.util.Map;

import javax.servlet.http.HttpServletResponse;

import org.apache.commons.lang3.StringUtils;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.jdbc.core.ColumnMapRowMapper;
import org.springframework.jdbc.core.ConnectionCallback;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.core.RowMapperResultSetExtractor;
import org.springframework.stereotype.Service;
import org.springframework.util.ObjectUtils;

import com.ihealthpharm.commons.JsonUtility;
import com.ihealthpharm.commons.TimeDurationUtility;
import com.ihealthpharm.config.SpringContextUtility;
import com.ihealthpharm.reports.dao.ReportsMappingRepository;
import com.ihealthpharm.reports.dto.HeaderDto;
import com.ihealthpharm.reports.helper.ReportsCommonUtility;
import com.ihealthpharm.reports.helper.ReportsExcelUtility;
import com.ihealthpharm.reports.helper.ReportsPDFUtility;
import com.ihealthpharm.reports.model.ReportsMappingModel;
import com.ihealthpharm.reports.service.ExcelReportGenerator;
import com.ihealthpharm.reports.service.ReportGenerator;
import com.ihealthpharm.reports.service.ReportsService;

import lombok.extern.slf4j.Slf4j;

/**
 * Deliberately NOT @Transactional.
 *
 * Many report procedures copy rows into a *_working table with
 * INSERT ... SELECT joined to stock, sales and sales_items. Inside a
 * transaction InnoDB keeps a shared lock on every row that copy read until
 * the transaction ends - and with the whole service transactional that was
 * after the PDF or spreadsheet had been written. On 5 Dec 2026 a year-long
 * Sales Profit Attribution PDF held the stock rows for over an hour: every
 * sale's item lines waited 50 s for them and failed, so bills were saved
 * without items and stock was not deducted.
 *
 * Each report query now runs on its own auto-committed connection at
 * READ COMMITTED (see runReportQuery), so the copy reads without locking
 * and nothing is held while the file is built.
 */
@Service
@Slf4j
public class ReportsServiceImpl implements ReportsService {

	/** MySQL: a write at READ COMMITTED needs row-based binary logging. */
	private static final int ER_BINLOG_STMT_MODE_AND_ROW_ENGINE = 1665;
	private static final int ER_BINLOG_LOGGING_IMPOSSIBLE = 1598;

	@Autowired
	private ReportsMappingRepository reportsMappingRepository;

	@Autowired
	private JdbcTemplate jdbcTemplate;
	
	@Autowired
	private ReportsPDFUtility reportsPDFUtility;

	@Autowired
	private ReportsExcelUtility reportsExcelUtility;

	@Autowired
	private ReportsCommonUtility reportsCommonUtility;
	
	@SuppressWarnings("unchecked")
	@Override
	public File generateReport(HttpServletResponse response, String inputJson,String reportType) throws Exception {
		File responseFile = null;
		Date start = new Date();

		if(ObjectUtils.isEmpty(inputJson)) 
			throw new Exception("Input Parameters can't be blank ");
		
		Map<String,Object> dataMap= (Map<String, Object>) JsonUtility.jsonToMap(inputJson);
		
		if(!dataMap.containsKey("ReportCode"))
			throw new Exception("Report Code can't be blank ");	

		
		ReportsMappingModel model = reportsMappingRepository.findByReportCode(String.valueOf(dataMap.get("ReportCode")));
		
		// Download options, not filters: prepareWhereClause only reads the
		// configured input parameters, so these never reach the query.
		//   AS_TABLE      print the rows as a plain table, even when the report
		//                 has its own generator (a till-roll receipt, say), so a
		//                 list of rows comes out as one sheet or one A4 table.
		//   ONLY_ROWS_WITH {"column": [values]} keep only the rows whose column
		//                 holds one of the values - the rows ticked in the grid.
		boolean asTable = Boolean.parseBoolean(String.valueOf(dataMap.get("AS_TABLE")));
		Object onlyRowsWith = dataMap.get("ONLY_ROWS_WITH");

		List<Map<String,Object>> responseList =getReportData(model,dataMap);
		if (onlyRowsWith instanceof Map && responseList != null) {
			for (Map.Entry<String, Object> keep : ((Map<String, Object>) onlyRowsWith).entrySet()) {
				if (!(keep.getValue() instanceof Collection))
					continue;
				Set<String> values = new HashSet<>();
				for (Object v : (Collection<Object>) keep.getValue())
					values.add(String.valueOf(v));
				responseList.removeIf(row -> !values.contains(String.valueOf(row.get(keep.getKey()))));
			}
		}
		if (asTable)
			addAmountReceivedTotal(model, responseList);

		String extension =".xls";
		if(StringUtils.equalsIgnoreCase("PDF", reportType))
			extension =".pdf";
		
		// A file of its own per request. This used to be tmpdir + report name,
		// shared by every download of the same report: two at once (several
		// receipts, or two users) wrote over and deleted each other's file and
		// sent back corrupt or empty spreadsheets. The browser names the saved
		// file itself, so the random suffix is never seen.
		responseFile = File.createTempFile(model.getReportName().replaceAll("[^A-Za-z0-9]+", "_") + "_", extension);
		
		
		if (StringUtils.equalsIgnoreCase("PDF", reportType)) {
			
			if (asTable || StringUtils.isBlank(model.getCustomReportGeneratorClazz()))
				reportsPDFUtility.generateReport(responseList, model, responseFile,inputJson);
			else {
				Class beanClass = Class.forName(model.getCustomReportGeneratorClazz());
				ReportGenerator reportGenerator = (ReportGenerator) SpringContextUtility.getBean(beanClass);
				reportGenerator.generateReport(responseList, model, responseFile,inputJson);
			}				
		
		}else {
			
			if (asTable || StringUtils.isBlank(model.getCustomExcelReportGeneratorClazz()))
				reportsExcelUtility.generateReport(responseList, model, responseFile,inputJson);
			else {
				Class beanClass = Class.forName(model.getCustomExcelReportGeneratorClazz());
				ExcelReportGenerator reportGenerator = (ExcelReportGenerator) SpringContextUtility.getBean(beanClass);
				reportGenerator.generateReport(responseList, model, responseFile,inputJson);
			}			
			
			
		}

		log.info("Service Duration [{}]", TimeDurationUtility.duration(start));
		return responseFile;

	}

	@Override
	public List<Map<String, Object>> getReportData(String inputJson) throws Exception {

		if(ObjectUtils.isEmpty(inputJson)) 
			throw new Exception("Input Parameters can't be blank ");
		
		Map<String,Object> dataMap= (Map<String, Object>) JsonUtility.jsonToMap(inputJson);
		
		if(!dataMap.containsKey("ReportCode"))
			throw new Exception("Report Code can't be blank ");
		

		ReportsMappingModel model = reportsMappingRepository.findByReportCode(String.valueOf(dataMap.get("ReportCode")));

		List<Map<String,Object>> responseList =getReportData(model,dataMap);
		
		return responseList;
		
		
	}
	
	/**
	 * A plain-table download skips the report's own generator, and with it the
	 * "Tot. Amt Rec" line the receipt prints under its rows. This puts that total
	 * back as a last row: the label in the first column, the sum under
	 * AMOUNT_RECEIVED, so it lands in its own column in Excel and the PDF alike.
	 * Reports without an AMOUNT_RECEIVED column are left as they are.
	 */
	private void addAmountReceivedTotal(ReportsMappingModel model, List<Map<String, Object>> responseList) {
		if (responseList == null || responseList.isEmpty()
				|| responseList.stream().noneMatch(row -> row.containsKey("AMOUNT_RECEIVED")))
			return;
		List<HeaderDto> headers = JsonUtility.jsonToList(model.getReportHeader(), HeaderDto.class);
		if (headers == null || headers.isEmpty())
			return;
		BigDecimal total = BigDecimal.ZERO;
		for (Map<String, Object> row : responseList) {
			Object value = row.get("AMOUNT_RECEIVED");
			if (value == null || StringUtils.isBlank(String.valueOf(value)))
				continue;
			try {
				total = total.add(new BigDecimal(String.valueOf(value).trim()));
			} catch (NumberFormatException e) {
				log.warn("Skipping non-numeric AMOUNT_RECEIVED [{}] in the total", value);
			}
		}
		Map<String, Object> totalRow = new LinkedHashMap<>();
		String labelColumn = headers.get(0).getColumnName();
		if (!"AMOUNT_RECEIVED".equals(labelColumn))
			totalRow.put(labelColumn, "TOT AMT REC");
		totalRow.put("AMOUNT_RECEIVED", total.setScale(2, RoundingMode.HALF_UP).toPlainString());
		responseList.add(totalRow);
	}

	private List<Map<String, Object>> getReportData(ReportsMappingModel model, Map<String, Object> dataMap) throws Exception {
						
		if(ObjectUtils.isEmpty(model))
			throw new Exception("Reports Mapping Not found for the given Report code "+ dataMap.get("ReportCode"));
		
		
		String SQL = reportsCommonUtility.prepareSQL(model);
		String Whereclause = reportsCommonUtility.prepareWhereClause(model,dataMap);
		
		log.info("SQL [{}]",SQL);
		log.info("WhereClause[{}]",Whereclause);
		
		return runReportQuery(SQL, Whereclause);
	}

	/**
	 * Runs a report's procedure without holding locks on the rows it reads.
	 *
	 * READ COMMITTED makes InnoDB read the source rows of INSERT ... SELECT as
	 * a consistent snapshot instead of locking them, so a report can never make
	 * a sale wait. The connection is auto-committed, and its isolation level is
	 * put back before it returns to the pool.
	 *
	 * If the server logs statements rather than rows, MySQL refuses those
	 * writes at READ COMMITTED; the query is then run once more at the
	 * connection's own level. Still auto-committed, so any lock lasts only as
	 * long as the copy itself, never while the file is built.
	 */
	private List<Map<String, Object>> runReportQuery(String sql, String whereClause) {
		return jdbcTemplate.execute((ConnectionCallback<List<Map<String, Object>>>) con -> {
			int originalIsolation = con.getTransactionIsolation();
			try {
				con.setTransactionIsolation(Connection.TRANSACTION_READ_COMMITTED);
				return query(con, sql, whereClause);
			} catch (SQLException e) {
				if (e.getErrorCode() != ER_BINLOG_STMT_MODE_AND_ROW_ENGINE
						&& e.getErrorCode() != ER_BINLOG_LOGGING_IMPOSSIBLE)
					throw e;
				log.warn("Report ran at READ COMMITTED was refused by binary logging ({}); running it at the default level",
						e.getMessage());
				con.setTransactionIsolation(originalIsolation);
				return query(con, sql, whereClause);
			} finally {
				con.setTransactionIsolation(originalIsolation);
			}
		});
	}

	private static List<Map<String, Object>> query(Connection con, String sql, String whereClause) throws SQLException {
		try (PreparedStatement ps = con.prepareStatement(sql)) {
			ps.setObject(1, whereClause);
			try (ResultSet rs = ps.executeQuery()) {
				return new RowMapperResultSetExtractor<>(new ColumnMapRowMapper()).extractData(rs);
			}
		}
	}

	@Override
	public List<ReportsMappingModel> getReportsDetails() {
		return reportsMappingRepository.findAll();
	}

	@Override
	public ReportsMappingModel getReportsDetailsByReportCode(String reportCode) {
		
		return reportsMappingRepository.findByReportCode(reportCode);
	}

}
