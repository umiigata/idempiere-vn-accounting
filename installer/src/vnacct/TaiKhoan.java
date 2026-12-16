package vnacct;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

import org.compiere.model.MAcctSchema;
import org.compiere.model.MElementValue;
import org.compiere.util.CacheMgt;
import org.compiere.util.DB;

/**
 * Bổ sung tài khoản còn thiếu và cây tài khoản cho một tenant. Cửa sổ tạo tenant của iDempiere chỉ nạp tài khoản mặc định,
 * bỏ dấu phẩy trong tên và bỏ qua tài khoản cha. Không đổi tên, loại hay số dư của tài khoản người dùng đã có.
 */
public class TaiKhoan extends ChayViec {
	@Override
	void chay() throws Exception {
		int client = tenant();
		login(client, 0, 100, 0);
		int schema = MAcctSchema.getClientAcctSchema(ctx, client)[0].get_ID();
		int element = DB.getSQLValueEx(null, "SELECT C_Element_ID FROM C_AcctSchema_Element WHERE C_AcctSchema_ID=? AND ElementType='AC'", schema);
		int tree = DB.getSQLValueEx(null, "SELECT AD_Tree_ID FROM C_Element WHERE C_Element_ID=?", element);
		Map<String, String[]> tk = doc(Path.of(System.getProperty("vn.taikhoan")));
		Map<String, Integer> ids = new HashMap<>();
		int them = 0;
		for (String[] f : tk.values()) {
			int id = DB.getSQLValueEx(null, "SELECT C_ElementValue_ID FROM C_ElementValue WHERE C_Element_ID=? AND Value=?", element, f[0]);
			boolean cha = "Yes".equals(f[6]);
			if (id <= 0) {
				MElementValue e = new MElementValue(ctx, f[0], f[1], f[2].isEmpty() ? null : f[2], f[3].substring(0, 1), "N", false, cha, null);
				e.setAD_Org_ID(0);
				e.setC_Element_ID(element);
				e.saveEx();
				id = e.get_ID();
				them++;
			} else {
				MElementValue e = new MElementValue(ctx, id, null);
				if (!e.getName().equals(f[1]) && e.getName().equals(f[1].replace(',', ' '))) { // tên bị mất dấu phẩy khi tạo tenant
					e.setName(f[1]);
					e.saveEx();
				}
				if (e.isSummary() != cha) say("CHU Y " + f[0] + ": đang là tài khoản " + (e.isSummary() ? "tổng hợp" : "chi tiết") + ", khác với tệp mẫu. Giữ nguyên.");
				if (!e.getAccountType().equals(f[3].substring(0, 1))) say("CHU Y " + f[0] + ": loại tài khoản là " + e.getAccountType() + ", khác với tệp mẫu. Giữ nguyên.");
			}
			ids.put(f[0], id);
		}
		int seq = 0;
		for (String[] f : tk.values())
			DB.executeUpdateEx("UPDATE AD_TreeNode SET Parent_ID=?, SeqNo=? WHERE AD_Tree_ID=? AND Node_ID=? AND COALESCE(Parent_ID,0)=0",
					new Object[] { f[8].isEmpty() ? 0 : ids.get(f[8]), ++seq * 10, tree, ids.get(f[0]) }, null);
		CacheMgt.get().reset();
		say("Tài khoản trong tệp " + tk.size() + ", thêm mới " + them);
	}

	/** Đọc tệp tài khoản; một tài khoản có thể lặp nhiều dòng vì dùng cho nhiều mục đích mặc định. */
	static Map<String, String[]> doc(Path p) throws Exception {
		Map<String, String[]> kq = new LinkedHashMap<>();
		for (String d : Files.readAllLines(p)) {
			if (d.isBlank() || d.startsWith("[")) continue;
			List<String> o = new ArrayList<>();
			StringBuilder b = new StringBuilder();
			boolean trong = false;
			for (char c : d.toCharArray()) {
				if (c == '"') trong = !trong;
				else if (c == ',' && !trong) { o.add(b.toString()); b.setLength(0); }
				else b.append(c);
			}
			o.add(b.toString());
			if (o.size() != 9) throw new IllegalStateException("Dòng sai số cột: " + d);
			kq.putIfAbsent(o.get(0), o.toArray(new String[0]));
		}
		return kq;
	}
}
