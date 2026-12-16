package vnacct;

import java.io.File;
import java.math.BigDecimal;
import java.nio.file.Files;
import java.sql.Timestamp;
import java.util.ArrayList;
import java.util.List;

import org.compiere.model.*;
import org.compiere.process.ProcessInfo;
import org.compiere.process.ProcessInfoParameter;
import org.compiere.process.ServerProcessCtl;
import org.compiere.util.CacheMgt;
import org.compiere.util.DB;
import org.compiere.util.Env;

/**
 * Khai báo 5 báo cáo, cửa sổ sửa lời thuyết minh vào từ điển và menu (chạy lại thì cập nhật mẫu in), hoặc xuất ra PDF/Excel.
 * Tham số do run.sh truyền qua -Dvn.*
 */
public class BaoCao extends ChayViec {
	static final String[][] BC = {
			{ "VN_B01_DN", "B01-DN Báo cáo tình hình tài chính" },
			{ "VN_B02_DN", "B02-DN Báo cáo kết quả hoạt động kinh doanh" },
			{ "VN_B03_DN", "B03-DN Báo cáo lưu chuyển tiền tệ" },
			{ "VN_S06_DN", "S06-DN Bảng cân đối số phát sinh" },
			{ "VN_B09_DN", "B09-DN Bản thuyết minh báo cáo tài chính" } };
	static final int MENU_CHA = 280; // Financial Reporting

	@Override
	void chay() throws Exception {
		if ("xuat".equals(System.getProperty("vn.viec"))) xuat();
		else cai();
	}

	// ---------- Cài ----------
	void cai() throws Exception {
		int client = tenant();
		login(0, 0, 100, 0);
		for (int i = 0; i < BC.length; i++) {
			int id = DB.getSQLValueEx(null, "SELECT AD_Process_ID FROM AD_Process WHERE Value=?", BC[i][0]);
			MProcess p = new MProcess(ctx, Math.max(id, 0), null);
			p.setValue(BC[i][0]);
			p.setName(BC[i][1]);
			p.setIsReport(true);
			p.setAccessLevel("3");
			p.setEntityType("U");
			p.setJasperReport("attachment:" + BC[i][0] + ".jrxml");
			p.setDescription("Theo mẫu Thông tư 99/2025/TT-BTC");
			p.saveEx();
			boolean moi = id <= 0;
			id = p.get_ID();
			para(id, 10, "C_AcctSchema_ID", "Lược đồ kế toán", 19, 0, 0, true, false, "@$C_AcctSchema_ID@", null);
			para(id, 20, "DateAcct", "Từ ngày - đến ngày", 15, 0, 0, true, true, "@SQL=SELECT date_trunc('year', now())", "@SQL=SELECT date_trunc('month', now()) + interval '1 month - 1 day'");
			para(id, 30, "AD_Org_ID", "Đơn vị (để trống = tất cả)", 200162, 322, 130, false, false, null, null);
			if (!BC[i][0].startsWith("VN_S06")) para(id, 40, "VN_HideZero", BC[i][0].startsWith("VN_B09") ? "Ẩn mục không có số liệu" : "Ẩn chỉ tiêu không có số liệu", 20, 0, 0, true, false, "Y", null);
			else para(id, 40, "IsSummary", "Chỉ tài khoản cấp 1", 20, 0, 0, true, false, "N", null);
			dinhKem(id, new File(System.getProperty("vn.jrxml"), BC[i][0] + ".jrxml"));
			if (DB.getSQLValueEx(null, "SELECT COUNT(*) FROM AD_Menu WHERE AD_Process_ID=?", id) == 0) {
				MMenu m = new MMenu(ctx, 0, null);
				m.setName(BC[i][1]);
				m.setIsSummary(false);
				m.setEntityType("U");
				m.setAction(MMenu.ACTION_Report);
				m.setAD_Process_ID(id);
				m.saveEx();
				DB.executeUpdateEx("UPDATE AD_TreeNodeMM SET Parent_ID=?, SeqNo=? WHERE AD_Tree_ID=10 AND Node_ID=?", new Object[] { MENU_CHA, 100 + i, m.get_ID() }, null);
			}
			quyen("AD_Process", id, moi, client);
			say(BC[i][1] + ": process " + id + ", số vai trò được dùng " + DB.getSQLValueEx(null, "SELECT COUNT(*) FROM AD_Process_Access WHERE IsActive='Y' AND AD_Process_ID=?", id));
		}
		cuaSoLoi(client);
		CacheMgt.get().reset();
	}

	/**
	 * iDempiere tự cấp quyền cho vai trò của mọi tenant khi tạo mới: lúc đó chỉ giữ tenant đang cài.
	 * Cài tiếp cho tenant khác thì thêm quyền cho tenant đó, không đụng quyền của tenant đã cài.
	 */
	void quyen(String bang, int id, boolean moi, int client) {
		if (moi) {
			DB.executeUpdateEx("DELETE FROM " + bang + "_Access WHERE " + bang + "_ID=? AND AD_Role_ID NOT IN (SELECT AD_Role_ID FROM AD_Role WHERE AD_Client_ID=?)", new Object[] { id, client }, null);
			return;
		}
		for (int role : DB.getIDsEx(null, "SELECT r.AD_Role_ID FROM AD_Role r WHERE r.AD_Client_ID=? AND r.IsActive='Y' AND r.IsManual='N' AND NOT EXISTS (SELECT 1 FROM "
				+ bang + "_Access a WHERE a.AD_Role_ID=r.AD_Role_ID AND a." + bang + "_ID=?)", client, id)) {
			PO q = bang.equals("AD_Process") ? new MProcessAccess(new MProcess(ctx, id, null), role) : new MWindowAccess(new MWindow(ctx, id, null), role);
			q.saveEx();
		}
	}

	// ---------- Bảng và cửa sổ "Nội dung thuyết minh B09" ----------
	static final String BANG = "VN_FS_Note", CUA_SO = "Nội dung thuyết minh B09";

	void cuaSoLoi(int client) throws Exception {
		int tableId = DB.getSQLValueEx(null, "SELECT AD_Table_ID FROM AD_Table WHERE TableName=?", BANG);
		if (tableId <= 0) {
			MTable t = new MTable(ctx, 0, null);
			t.setTableName(BANG);
			t.setName(CUA_SO);
			t.setAccessLevel("3");
			t.setEntityType("U");
			t.setIsDeleteable(false); // muốn bỏ thì tắt Hoạt động; xóa hẳn thì lần cài sau lại thêm lời mẫu
			t.setIsChangeLog(true);
			t.saveEx();
			tableId = t.get_ID();
		}
		// tên, nhãn, kiểu, độ dài, mặc định, cờ: K khóa, M bắt buộc, X không sửa, S ô tìm, I định danh
		Object[][] cot = {
				{ BANG + "_ID", CUA_SO, 13, 22, null, "KM" }, { "AD_Client_ID", "Tenant", 19, 22, "@#AD_Client_ID@", "MX" }, { "AD_Org_ID", "Đơn vị", 19, 22, "0", "MX" },
				{ "Value", "Mục", 10, 40, null, "MSIX" }, { "Name", "Tên mục", 10, 255, null, "MSIX" }, { "TextMsg", "Nội dung", 36, 0, null, "" },
				{ "IsActive", "Hoạt động", 20, 1, "Y", "M" }, { "Created", "Tạo lúc", 16, 7, "SYSDATE", "MX" }, { "CreatedBy", "Người tạo", 30, 22, null, "MX" },
				{ "Updated", "Sửa lúc", 16, 7, "SYSDATE", "MX" }, { "UpdatedBy", "Người sửa", 30, 22, null, "MX" }, { BANG + "_UU", CUA_SO + " UUID", 200231, 36, null, "" } };
		int dinhDanh = 1;
		for (Object[] c : cot) {
			String ten = (String) c[0], co = (String) c[5];
			if (DB.getSQLValueEx(null, "SELECT COUNT(*) FROM AD_Column WHERE AD_Table_ID=? AND ColumnName=?", tableId, ten) > 0) continue;
			int el = DB.getSQLValueEx(null, "SELECT AD_Element_ID FROM AD_Element WHERE UPPER(ColumnName)=UPPER(?)", ten);
			if (el <= 0) {
				M_Element e = new M_Element(ctx, 0, null);
				e.setColumnName(ten);
				e.setName((String) c[1]);
				e.setPrintName((String) c[1]);
				e.setEntityType("U");
				e.saveEx();
				el = e.get_ID();
			}
			MColumn m = new MColumn(ctx, 0, null);
			m.setAD_Table_ID(tableId);
			m.setAD_Element_ID(el);
			m.setColumnName(ten);
			m.setName((String) c[1]);
			m.setVersion(Env.ONE);
			m.setEntityType("U");
			m.setAD_Reference_ID((Integer) c[2]);
			if (ten.endsWith("edBy")) m.setAD_Reference_Value_ID(110);
			m.setFieldLength((Integer) c[3]);
			m.setDefaultValue((String) c[4]);
			m.setIsMandatory(co.contains("M"));
			m.setIsKey(co.contains("K"));
			m.setIsUpdateable(!co.contains("X") && !co.contains("K"));
			m.setIsSelectionColumn(co.contains("S"));
			m.setIsIdentifier(co.contains("I"));
			m.setSeqNo(co.contains("I") ? dinhDanh++ : 0);
			m.saveEx();
		}
		if (DB.getSQLValueEx(null, "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='adempiere' AND table_name=?", BANG.toLowerCase()) == 0) {
			MTable t = new MTable(ctx, tableId, null);
			DB.executeUpdateEx(t.getSQLCreate(), null);
			say("Tao bang " + BANG);
		}
		CacheMgt.get().reset();
		int w = DB.getSQLValueEx(null, "SELECT AD_Window_ID FROM AD_Window WHERE Name=?", CUA_SO);
		boolean cuaSoMoi = w <= 0;
		if (cuaSoMoi) {
			MWindow win = new MWindow(ctx, 0, null);
			win.setName(CUA_SO);
			win.setWindowType("M");
			win.setEntityType("U");
			win.saveEx();
			w = win.get_ID();
			MTab tab = new MTab(win);
			tab.setAD_Table_ID(tableId);
			tab.setName(CUA_SO);
			tab.setSeqNo(10);
			tab.setTabLevel(0);
			tab.setIsSingleRow(false);
			tab.setEntityType("U");
			tab.setOrderByClause(BANG + "." + BANG + "_ID");
			tab.saveEx();
			String[] hien = { "Value", "Name", "TextMsg", "IsActive", "AD_Client_ID", "AD_Org_ID", BANG + "_ID" };
			for (int i = 0; i < hien.length; i++) {
				MField f = new MField(tab);
				f.setAD_Column_ID(DB.getSQLValueEx(null, "SELECT AD_Column_ID FROM AD_Column WHERE AD_Table_ID=? AND ColumnName=?", tableId, hien[i]));
				f.setName(new String[] { "Mục", "Tên mục", "Nội dung", "Hoạt động", "Tenant", "Đơn vị", "ID" }[i]);
				f.setIsCentrallyMaintained(false);
				f.setEntityType("U");
				f.setIsDisplayed(i < 4);
				f.setIsDisplayedGrid(i < 4);
				f.setSeqNo((i + 1) * 10);
				f.setSeqNoGrid((i + 1) * 10);
				f.setXPosition(i == 1 ? 4 : i == 3 ? 2 : 1);
				f.setColumnSpan(i == 2 ? 5 : 2);
				if (i < 3) f.setDisplayLength(new int[] { 8, 50, 70 }[i]);
				if (i == 2) f.setNumLines(12);
				f.saveEx();
			}
			MMenu m = new MMenu(ctx, 0, null);
			m.setName(CUA_SO);
			m.setIsSummary(false);
			m.setEntityType("U");
			m.setAction(MMenu.ACTION_Window);
			m.setAD_Window_ID(w);
			m.saveEx();
			DB.executeUpdateEx("UPDATE AD_TreeNodeMM SET Parent_ID=?, SeqNo=? WHERE AD_Tree_ID=10 AND Node_ID=?", new Object[] { MENU_CHA, 100 + BC.length, m.get_ID() }, null);
		}
		quyen("AD_Window", w, cuaSoMoi, client);
		// Thêm lời mẫu cho mục chưa có; không đụng tới lời người dùng đã sửa
		Env.setContext(ctx, Env.AD_CLIENT_ID, client);
		int them = 0;
		List<List<Object>> thieu = DB.getSQLArrayObjectsEx(null, "SELECT m.muc, m.ten, COALESCE(l.noi_dung,'') FROM vn_fs_tm_muc m LEFT JOIN vn_fs_tm_loi l ON l.muc=m.muc WHERE m.kieu<>'PHAN' AND NOT EXISTS (SELECT 1 FROM VN_FS_Note n WHERE n.AD_Client_ID=? AND n.Value=m.muc) ORDER BY m.thu_tu", client);
		if (thieu != null) for (List<Object> r : thieu) { // hàm trả về null khi không có dòng nào
			PO n = MTable.get(ctx, BANG).getPO(0, null);
			n.setAD_Org_ID(0);
			n.set_ValueOfColumn("Value", r.get(0));
			n.set_ValueOfColumn("Name", r.get(1));
			n.set_ValueOfColumn("TextMsg", r.get(2));
			n.saveEx();
			them++;
		}
		Env.setContext(ctx, Env.AD_CLIENT_ID, 0);
		say(CUA_SO + ": them " + them + " muc, so vai tro duoc dung " + DB.getSQLValueEx(null, "SELECT COUNT(*) FROM AD_Window_Access WHERE IsActive='Y' AND AD_Window_ID=?", w));
	}

	void para(int process, int seq, String col, String name, int ref, int refValue, int rule, boolean mandatory, boolean range, String def, String def2) {
		int id = DB.getSQLValueEx(null, "SELECT AD_Process_Para_ID FROM AD_Process_Para WHERE AD_Process_ID=? AND ColumnName=?", process, col);
		MProcessPara p = new MProcessPara(ctx, Math.max(id, 0), null);
		p.setAD_Process_ID(process);
		p.setSeqNo(seq);
		p.setColumnName(col);
		p.setName(name);
		p.setAD_Reference_ID(ref);
		if (refValue > 0) p.setAD_Reference_Value_ID(refValue);
		if (rule > 0) p.setAD_Val_Rule_ID(rule);
		p.setIsMandatory(mandatory);
		p.setIsRange(range);
		p.setDefaultValue(def);
		p.setDefaultValue2(def2);
		p.setFieldLength(ref == 200162 ? 2000 : 22);
		p.setEntityType("U");
		p.setIsCentrallyMaintained(false);
		p.saveEx();
	}

	void dinhKem(int process, File f) throws Exception {
		MAttachment a = MAttachment.get(ctx, MProcess.Table_ID, process);
		if (a == null) a = new MAttachment(ctx, MProcess.Table_ID, process, null, null);
		for (int i = a.getEntryCount() - 1; i >= 0; i--)
			if (f.getName().equals(a.getEntryName(i))) a.deleteEntry(i);
		a.addEntry(f.getName(), Files.readAllBytes(f.toPath()));
		a.saveEx();
	}

	// ---------- Xuất thử, đi đúng đường máy chủ dùng khi chạy báo cáo ----------
	void xuat() throws Exception {
		int client = tenant();
		int user = DB.getSQLValueEx(null, "SELECT AD_User_ID FROM AD_User WHERE AD_Client_ID=? AND Name=?", client, System.getProperty("vn.user"));
		int role = DB.getSQLValueEx(null, "SELECT MIN(AD_Role_ID) FROM AD_User_Roles WHERE AD_User_ID=?", user);
		login(client, DB.getSQLValueEx(null, "SELECT MIN(AD_Org_ID) FROM AD_Org WHERE AD_Client_ID=?", client), user, role);
		int schema = MAcctSchema.getClientAcctSchema(ctx, client)[0].get_ID();
		File ra = new File(System.getProperty("vn.ra"));
		for (String[] b : BC)
			for (String ext : new String[] { "pdf", "xlsx" }) {
				int id = DB.getSQLValueEx(null, "SELECT AD_Process_ID FROM AD_Process WHERE Value=?", b[0]);
				ProcessInfo pi = new ProcessInfo(b[1], id);
				pi.setAD_Client_ID(client);
				pi.setAD_User_ID(user);
				List<ProcessInfoParameter> l = new ArrayList<>();
				l.add(new ProcessInfoParameter("C_AcctSchema_ID", BigDecimal.valueOf(schema), null, "", ""));
				l.add(new ProcessInfoParameter("DateAcct", Timestamp.valueOf(System.getProperty("vn.tu") + " 00:00:00"), Timestamp.valueOf(System.getProperty("vn.den") + " 00:00:00"), "", ""));
				l.add(new ProcessInfoParameter(b[0].startsWith("VN_S06") ? "IsSummary" : "VN_HideZero", b[0].startsWith("VN_S06") ? "N" : "Y", null, "", ""));
				if (System.getProperty("vn.org") != null) l.add(new ProcessInfoParameter("AD_Org_ID", System.getProperty("vn.org"), null, "", ""));
				pi.setParameter(l.toArray(new ProcessInfoParameter[0]));
				pi.setExport(true);
				pi.setExportFileExtension(ext);
				MPInstance in = new MPInstance(ctx, id, 0, 0, null);
				in.saveEx();
				pi.setAD_PInstance_ID(in.get_ID());
				ServerProcessCtl.process(pi, null);
				if (pi.isError() || pi.getExportFile() == null) throw new IllegalStateException(b[0] + ": " + pi.getSummary());
				File f = new File(ra, b[0].substring(3) + "." + ext);
				Files.copy(pi.getExportFile().toPath(), f.toPath(), java.nio.file.StandardCopyOption.REPLACE_EXISTING);
				say("Xuat " + f.getName() + " " + f.length());
			}
	}
}
