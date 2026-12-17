package vnacct;

import org.compiere.model.MAccount;
import org.compiere.model.MAcctSchema;
import org.compiere.model.MCharge;
import org.compiere.print.MPrintFormat;
import org.compiere.util.CacheMgt;
import org.compiere.util.DB;

/**
 * Mẫu in "Bảng kê thuế GTGT" trên báo cáo có sẵn "Invoice Tax" (RV_C_InvoiceTax), và tùy chọn ba khoản nộp thuế để ghi thẳng trên sổ phụ ngân hàng.
 * Chỉ thêm cái còn thiếu. Không sửa mẫu in hay khoản mục người dùng đã có.
 */
public class Thue extends ChayViec {
	static final String MAU = "Bảng kê thuế GTGT", VIEW = "RV_C_InvoiceTax";
	static final int KHO_A4_NGANG = 102, PHONG_CHU_9 = 163; // có sẵn trong iDempiere
	/** Cột, tên in, độ rộng. Hai cột đầu để gom nhóm, hai cột cuối để cộng */
	static final String[][] COT = { { "IsSOTrx", "Bán ra", "40" }, { "C_Tax_ID", "Thuế suất", "85" }, { "DateInvoiced", "Ngày HĐ", "60" }, { "DocumentNo", "Số", "55" },
			{ "C_BPartner_ID", "Đối tác", "115" }, { "TaxID", "Mã số thuế", "65" }, { "C_DocType_ID", "Loại chứng từ", "80" }, { "TaxBaseAmt", "Tiền chưa thuế", "85" }, { "TaxAmt", "Tiền thuế", "75" } };
	static final String[][] KHOAN = { { "Nộp thuế GTGT", "33311" }, { "Nộp thuế thu nhập doanh nghiệp", "3334" }, { "Nộp thuế thu nhập cá nhân", "3335" } };

	@Override
	void chay() throws Exception {
		int client = tenant();
		login(client, 0, 100, 0);
		boolean khoan = "khoan-nop".equals(System.getProperty("vn.them"));
		MAcctSchema as = MAcctSchema.getClientAcctSchema(ctx, client)[0];
		int[] tk = new int[KHOAN.length];
		int nhom = 0;
		if (khoan) { // kiểm tra đủ điều kiện trước khi ghi bất cứ thứ gì
			for (int i = 0; i < tk.length; i++) {
				tk[i] = DB.getSQLValueEx(null, "SELECT e.C_ElementValue_ID FROM C_ElementValue e JOIN C_AcctSchema_Element s ON s.C_Element_ID=e.C_Element_ID AND s.ElementType='AC'"
						+ " WHERE s.C_AcctSchema_ID=? AND e.Value=? AND e.IsSummary='N' AND e.IsActive='Y'", as.get_ID(), KHOAN[i][1]);
				if (tk[i] <= 0) throw new IllegalStateException("không có tài khoản chi tiết " + KHOAN[i][1] + ". Chạy lệnh tai-khoan trước.");
			}
			// Khoản nộp thuế không chịu thuế GTGT: ưu tiên nhóm thuế chỉ có mức 0%
			nhom = DB.getSQLValueEx(null, "SELECT c.C_TaxCategory_ID FROM C_TaxCategory c WHERE c.AD_Client_ID=? AND c.IsActive='Y'"
					+ " ORDER BY CASE WHEN (SELECT MAX(ABS(t.Rate)) FROM C_Tax t WHERE t.C_TaxCategory_ID=c.C_TaxCategory_ID AND t.IsActive='Y')=0 THEN 0 ELSE 1 END, c.IsDefault DESC, c.C_TaxCategory_ID", client);
			if (nhom <= 0) throw new IllegalStateException("tenant chưa có nhóm thuế nào");
		}
		mauIn(client);
		if (khoan) for (int i = 0; i < tk.length; i++) khoanNop(client, as, KHOAN[i][0], KHOAN[i][1], tk[i], nhom);
		CacheMgt.get().reset();
	}

	void mauIn(int client) {
		int view = DB.getSQLValueEx(null, "SELECT AD_ReportView_ID FROM AD_ReportView WHERE Name=? AND AD_Client_ID=0", VIEW);
		if (view <= 0) throw new IllegalStateException("không thấy báo cáo có sẵn " + VIEW);
		if (DB.getSQLValueEx(null, "SELECT COUNT(*) FROM AD_PrintFormat WHERE AD_Client_ID=? AND AD_ReportView_ID=? AND Name=?", client, view, MAU) > 0) {
			say(MAU + ": đã có, giữ nguyên");
			return;
		}
		boolean coMacDinh = DB.getSQLValueEx(null, "SELECT COUNT(*) FROM AD_PrintFormat WHERE AD_Client_ID=? AND AD_ReportView_ID=? AND IsDefault='Y' AND IsActive='Y'", client, view) > 0;
		MPrintFormat f = MPrintFormat.createFromReportView(ctx, view, MAU);
		try {
			DB.executeUpdateEx("UPDATE AD_PrintFormatItem SET IsPrinted='N', IsOrderBy='N', SortNo=0, IsGroupBy='N', IsSummarized='N', SeqNo=0 WHERE AD_PrintFormat_ID=?", new Object[] { f.get_ID() }, null);
			for (int i = 0; i < COT.length; i++) {
				int id = DB.getSQLValueEx(null, "SELECT i.AD_PrintFormatItem_ID FROM AD_PrintFormatItem i JOIN AD_Column c ON c.AD_Column_ID=i.AD_Column_ID WHERE i.AD_PrintFormat_ID=? AND c.ColumnName=?", f.get_ID(), COT[i][0]);
				if (id <= 0) throw new IllegalStateException("báo cáo " + VIEW + " không có cột " + COT[i][0]);
				String sapXep = i < 4 ? "Y" : "N";
				DB.executeUpdateEx("UPDATE AD_PrintFormatItem SET IsActive='Y', IsPrinted='Y', SeqNo=?, IsOrderBy=?, SortNo=?, IsGroupBy=?, IsSummarized=?, PrintName=?, MaxWidth=?, IsFixedWidth='Y', IsSuppressNull='N', FormatPattern=? WHERE AD_PrintFormatItem_ID=?",
						new Object[] { (i + 1) * 10, sapXep, i < 4 ? (i + 1) * 10 : 0, i < 2 ? "Y" : "N", i >= COT.length - 2 ? "Y" : "N", COT[i][1], Integer.parseInt(COT[i][2]), i >= COT.length - 2 ? "#,##0.##" : null, id }, null);
				DB.executeUpdateEx("UPDATE AD_PrintFormatItem_Trl SET PrintName=?, IsTranslated='Y' WHERE AD_PrintFormatItem_ID=?", new Object[] { COT[i][1], id }, null);
			}
			DB.executeUpdateEx("UPDATE AD_PrintFormat SET Name=?, IsDefault=?, AD_PrintPaper_ID=?, AD_PrintFont_ID=? WHERE AD_PrintFormat_ID=?", new Object[] { MAU, coMacDinh ? "N" : "Y", KHO_A4_NGANG, PHONG_CHU_9, f.get_ID() }, null);
		} catch (RuntimeException e) { // không để lại mẫu in dở dang
			DB.executeUpdateEx("DELETE FROM AD_PrintFormat WHERE AD_PrintFormat_ID=?", new Object[] { f.get_ID() }, null);
			throw e;
		}
		say(MAU + ": đã thêm" + (coMacDinh ? ". Tenant đã có mẫu mặc định khác nên giữ mẫu đó; chọn mẫu này trong ô mẫu in khi xem báo cáo." : ", đặt làm mẫu mặc định"));
	}

	void khoanNop(int client, MAcctSchema as, String ten, String so, int tk, int nhom) {
		if (DB.getSQLValueEx(null, "SELECT COUNT(*) FROM C_Charge WHERE AD_Client_ID=? AND Name=?", client, ten) > 0) {
			say(ten + ": đã có, giữ nguyên");
			return;
		}
		MAccount a = MAccount.get(ctx, client, 0, as.get_ID(), tk, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, null);
		MCharge c = new MCharge(ctx, 0, null);
		c.setAD_Org_ID(0);
		c.setName(ten);
		c.setC_TaxCategory_ID(nhom);
		c.saveEx();
		DB.executeUpdateEx("UPDATE C_Charge_Acct SET Ch_Expense_Acct=? WHERE C_Charge_ID=? AND C_AcctSchema_ID=?", new Object[] { a.get_ID(), c.get_ID(), as.get_ID() }, null);
		say(ten + ": đã thêm, ghi vào tài khoản " + so);
	}
}
