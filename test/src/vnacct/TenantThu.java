package vnacct;

import java.io.File;
import java.math.BigDecimal;
import java.nio.file.Files;
import java.nio.file.Path;
import java.sql.Timestamp;

import org.compiere.model.*;
import org.compiere.print.MPrintFormat;
import org.compiere.print.PrintUtil;
import org.compiere.print.ReportEngine;
import org.compiere.process.DocAction;
import org.compiere.process.DocumentEngine;
import org.compiere.util.*;

/** Tạo tenant trống với tệp tài khoản của repo, đúng cách cửa sổ Initial Client Setup làm. Bước "but-toan" lập và ghi sổ bút toán mẫu. */
public class TenantThu extends ChayViec {
	static final int VN = 340, VND = 234;

	static void can(boolean ok, String m) { if (!ok) throw new IllegalStateException(m); }

	@Override
	void chay() throws Exception {
		switch (System.getProperty("vn.viec")) {
		case "tenant-thu": taoTenant(); break;
		case "but-toan": butToan(); break;
		case "hoa-don": hoaDon(); break;
		default: inBangKe();
		}
	}

	void taoTenant() throws Exception {
		login(0, 0, 100, 0);
		String ten = System.getProperty("vn.tenant");
		MSetup ms = new MSetup(ctx, 9999, false);
		can(ms.createClient(ten, "CTM", "Công ty Mẫu", "MauAdmin", "MauUser", null, null, null, null, null, null, null, true), "createClient " + ms.getInfo());
		can(ms.createCalendar() > 0, "calendar");
		can(ms.createAccounting(new KeyNamePair(VND, "VND"), true, true, false, false, false, false, new File(System.getProperty("vn.taikhoan")), false, false), "accounting " + ms.getInfo());
		can(ms.createAndValidateDocumentTypes(), "doctypes " + ms.getInfo());
		can(ms.createEntities(VN, "Hà Nội", 0, VND, null, "Số 1 Đường Mẫu"), "entities " + ms.getInfo());
		int client = ms.getAD_Client_ID();
		PrintUtil.setupPrintForm(client, null);
		CacheMgt.get().reset();
		login(client, 0, 100, 0);
		for (String n : new String[] { "2025", "2026" }) {
			int cal = DB.getSQLValueEx(null, "SELECT C_Calendar_ID FROM C_Calendar WHERE AD_Client_ID=?", client);
			if (DB.getSQLValueEx(null, "SELECT COUNT(*) FROM C_Year WHERE AD_Client_ID=? AND FiscalYear=?", client, n) > 0) continue;
			MYear y = new MYear(ctx, 0, null);
			y.setAD_Org_ID(0);
			y.setC_Calendar_ID(cal);
			y.setFiscalYear(n);
			y.saveEx();
			can(y.createStdPeriods(null, Timestamp.valueOf(n + "-01-01 00:00:00"), "MM/yyyy"), "kỳ " + n);
		}
		MAcctSchema as = new MAcctSchema(ctx, MAcctSchema.getClientAcctSchema(ctx, client)[0].get_ID(), null);
		as.setAutoPeriodControl(false);
		as.saveEx();
		DB.executeUpdateEx("UPDATE C_PeriodControl SET PeriodStatus='O', PeriodAction='N' WHERE AD_Client_ID=?", new Object[] { client }, null);
		for (String v : new String[] { "KH1", "KH2", "NCC1", "NCC2" }) {
			MBPartner b = new MBPartner(ctx, 0, null);
			b.setAD_Org_ID(0);
			b.setValue(v);
			b.setName((v.startsWith("KH") ? "Khách hàng " : "Nhà cung cấp ") + v.charAt(v.length() - 1));
			b.setC_BP_Group_ID(DB.getSQLValueEx(null, "SELECT MIN(C_BP_Group_ID) FROM C_BP_Group WHERE AD_Client_ID=?", client));
			b.saveEx();
		}
		say("Tenant " + client);
	}

	void butToan() throws Exception {
		int client = tenant(), org = DB.getSQLValueEx(null, "SELECT MIN(AD_Org_ID) FROM AD_Org WHERE AD_Client_ID=?", client);
		login(client, org, 100, 0);
		Env.setContext(ctx, Env.C_CURRENCY_ID, VND);
		MAcctSchema as = MAcctSchema.getClientAcctSchema(ctx, client)[0];
		int loai = DB.getSQLValueEx(null, "SELECT MIN(C_DocType_ID) FROM C_DocType WHERE AD_Client_ID=? AND DocBaseType='GLJ' AND Name='GL Journal'", client), n = 0;
		for (String d : Files.readAllLines(Path.of(System.getProperty("vn.buttoan")))) {
			if (d.startsWith("ngay")) continue;
			String[] f = d.split(",", -1);
			Timestamp ngay = Timestamp.valueOf(f[0] + " 00:00:00");
			int bp = f[4].isEmpty() ? 0 : DB.getSQLValueEx(null, "SELECT C_BPartner_ID FROM C_BPartner WHERE AD_Client_ID=? AND Value=?", client, f[4]);
			BigDecimal so = new BigDecimal(f[3]).movePointRight(6).setScale(0);
			MJournal j = new MJournal(ctx, 0, null);
			j.setAD_Org_ID(org);
			j.setC_AcctSchema_ID(as.get_ID());
			j.setC_DocType_ID(loai);
			j.setDescription("Bút toán mẫu " + f[1] + "/" + f[2]);
			j.setPostingType(MJournal.POSTINGTYPE_Actual);
			j.setGL_Category_ID(DB.getSQLValueEx(null, "SELECT MIN(GL_Category_ID) FROM GL_Category WHERE AD_Client_ID=? AND CategoryType='M'", client));
			j.setDateDoc(ngay);
			j.setDateAcct(ngay);
			j.setC_Period_ID(MPeriod.getC_Period_ID(ctx, ngay, org));
			j.setC_Currency_ID(VND);
			j.setC_ConversionType_ID(MConversionType.getDefault(client));
			j.setCurrencyRate(BigDecimal.ONE);
			j.saveEx();
			for (int i = 1; i <= 2; i++) {
				int tk = DB.getSQLValueEx(null, "SELECT C_ElementValue_ID FROM C_ElementValue WHERE AD_Client_ID=? AND Value=? AND IsSummary='N'", client, f[i]);
				can(tk > 0, "không có tài khoản chi tiết " + f[i]);
				MAccount a = MAccount.get(ctx, client, org, as.get_ID(), tk, 0, 0, bp, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, null);
				MJournalLine l = new MJournalLine(j);
				l.setLine(i * 10);
				l.setC_ValidCombination_ID(a.get_ID());
				l.setAccount_ID(tk);
				if (bp > 0) l.setC_BPartner_ID(bp);
				BigDecimal no = i == 1 ? so : Env.ZERO, co = i == 2 ? so : Env.ZERO;
				l.setAmtSourceDr(no);
				l.setAmtSourceCr(co);
				l.setAmtAcct(no, co);
				l.saveEx();
			}
			j.load(null);
			j.setDocAction(DocAction.ACTION_Complete);
			boolean ok = j.processIt(DocAction.ACTION_Complete);
			j.saveEx();
			can(ok, f[1] + "/" + f[2] + ": " + j.getProcessMsg());
			j.load(null);
			if (!j.isPosted()) {
				String loi = DocumentEngine.postImmediate(ctx, client, MJournal.Table_ID, j.get_ID(), true, null);
				can(loi == null || loi.isEmpty(), f[1] + "/" + f[2] + " ghi sổ: " + loi);
			}
			n++;
		}
		say("Đã ghi sổ " + n + " bút toán");
	}

	/** Hóa đơn mẫu cho bảng kê thuế: bán (có hóa đơn trên 10 tỷ để thử độ rộng cột), khách trả lại, mua hai mức thuế, và một hóa đơn tháng sau phải nằm ngoài bảng kê. */
	void hoaDon() throws Exception {
		int client = tenant(), org = DB.getSQLValueEx(null, "SELECT MIN(AD_Org_ID) FROM AD_Org WHERE AD_Client_ID=?", client);
		login(client, org, 100, 0);
		Env.setContext(ctx, Env.C_CURRENCY_ID, VND);
		int[] muc = { khoanThue("10"), khoanThue("8") };
		hoaDon(client, org, true, "KH1", "ARI", "2026-12-05", 12100, muc[0]);
		hoaDon(client, org, true, "KH1", "ARC", "2026-12-20", 20, muc[0]);
		hoaDon(client, org, true, "KH2", "ARI", "2026-12-21", 50, muc[1]);
		hoaDon(client, org, false, "NCC1", "API", "2026-12-06", 60, muc[0]);
		hoaDon(client, org, false, "NCC2", "API", "2026-12-07", 25, muc[1]);
		hoaDon(client, org, false, "NCC2", "API", "2026-11-30", 999, muc[1]);
		say("Đã lập 6 hóa đơn");
	}

	int khoanThue(String phanTram) {
		MTaxCategory n = new MTaxCategory(ctx, 0, null);
		n.setAD_Org_ID(0);
		n.setName("GTGT " + phanTram + "%");
		n.saveEx();
		MTax t = new MTax(ctx, "GTGT " + phanTram + "%", new BigDecimal(phanTram), n.get_ID(), null);
		t.setAD_Org_ID(0);
		t.setValidFrom(Timestamp.valueOf("2025-07-01 00:00:00"));
		t.saveEx();
		MCharge c = new MCharge(ctx, 0, null);
		c.setAD_Org_ID(0);
		c.setName("Dịch vụ " + phanTram + "%");
		c.setC_TaxCategory_ID(n.get_ID());
		c.saveEx();
		return c.get_ID() * 1000 + Integer.parseInt(phanTram);
	}

	void hoaDon(int client, int org, boolean ban, String doiTac, String loai, String ngay, int trieu, int muc) {
		MBPartner b = new MBPartner(ctx, DB.getSQLValueEx(null, "SELECT C_BPartner_ID FROM C_BPartner WHERE AD_Client_ID=? AND Value=?", client, doiTac), null);
		if (b.getLocations(true).length == 0) {
			MLocation d = new MLocation(ctx, VN, 0, "Hà Nội", null);
			d.setAD_Org_ID(0);
			d.saveEx();
			MBPartnerLocation l = new MBPartnerLocation(b);
			l.setC_Location_ID(d.get_ID());
			l.saveEx();
			b.setTaxID((ban ? "010000000" : "020000000") + doiTac.charAt(doiTac.length() - 1));
			b.saveEx();
		}
		Timestamp n = Timestamp.valueOf(ngay + " 00:00:00");
		MInvoice h = new MInvoice(ctx, 0, null);
		h.setAD_Org_ID(org);
		h.setC_DocTypeTarget_ID(DB.getSQLValueEx(null, "SELECT MIN(C_DocType_ID) FROM C_DocType WHERE AD_Client_ID=? AND DocBaseType=?", client, loai));
		h.setIsSOTrx(ban);
		h.setBPartner(b);
		h.setDateInvoiced(n);
		h.setDateAcct(n);
		h.setM_PriceList_ID(DB.getSQLValueEx(null, "SELECT MIN(M_PriceList_ID) FROM M_PriceList WHERE AD_Client_ID=?", client));
		h.setC_Currency_ID(VND);
		h.setC_PaymentTerm_ID(DB.getSQLValueEx(null, "SELECT MIN(C_PaymentTerm_ID) FROM C_PaymentTerm WHERE AD_Client_ID=?", client));
		h.setSalesRep_ID(100);
		h.saveEx();
		MInvoiceLine l = new MInvoiceLine(h);
		l.setC_Charge_ID(muc / 1000);
		l.setQty(1);
		l.setPrice(new BigDecimal(trieu).movePointRight(6));
		l.setC_Tax_ID(DB.getSQLValueEx(null, "SELECT C_Tax_ID FROM C_Tax WHERE AD_Client_ID=? AND Name=?", client, "GTGT " + muc % 1000 + "%"));
		l.saveEx();
		h.load(null);
		boolean ok = h.processIt(DocAction.ACTION_Complete);
		h.saveEx();
		can(ok, "hóa đơn " + ngay + ": " + h.getProcessMsg());
	}

	/** In bảng kê tháng 12/2026 bằng đúng máy in báo cáo của iDempiere, ra CSV để so số và PDF để xem thử */
	void inBangKe() throws Exception {
		int client = tenant();
		login(client, 0, 100, DB.getSQLValueEx(null, "SELECT MIN(AD_Role_ID) FROM AD_Role WHERE AD_Client_ID=? AND IsManual='N'", client));
		int id = DB.getSQLValueEx(null, "SELECT AD_PrintFormat_ID FROM AD_PrintFormat WHERE AD_Client_ID=? AND Name=? AND IsDefault='Y'", client, Thue.MAU);
		can(id > 0, "không thấy mẫu in mặc định " + Thue.MAU);
		MPrintFormat f = MPrintFormat.get(ctx, id, true);
		Language vi = Language.getLanguage("vi_VN");
		f.setLanguage(vi);
		f.setTranslationLanguage(vi);
		MQuery q = new MQuery(Thue.VIEW);
		q.addRangeRestriction("DateAcct", Timestamp.valueOf("2026-12-01 00:00:00"), Timestamp.valueOf("2026-12-31 00:00:00"), "Ngày hạch toán", "01/12/2026", "31/12/2026");
		ReportEngine re = new ReportEngine(ctx, f, q, new PrintInfo(Thue.MAU, f.getAD_Table_ID(), 0));
		String ra = System.getProperty("vn.ra");
		can(re.createCSV(new File(ra, "BANG_KE_THUE_GTGT.csv"), ';', vi), "không xuất được CSV");
		can(re.createPDF(new File(ra, "BANG_KE_THUE_GTGT.pdf")), "không xuất được PDF");
		int trang = re.getLayout().getNumberOfPages();
		can(trang == 1, "bảng kê phải vừa một trang ngang, đang ra " + trang + " trang");
		say("Đã in " + Thue.MAU);
	}
}
