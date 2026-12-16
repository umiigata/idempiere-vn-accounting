package vnacct;

import java.util.Properties;

import org.compiere.Adempiere;
import org.compiere.model.MRole;
import org.compiere.util.DB;
import org.compiere.util.Env;
import org.eclipse.equinox.app.IApplication;
import org.eclipse.equinox.app.IApplicationContext;

/** Điểm vào chung: nối database, kiểm tra đúng database rồi chạy lớp nêu ở -Dvn.lop. */
public class ChayViec implements IApplication {
	Properties ctx;

	void chay() throws Exception {}

	@Override public void stop() {}

	static void say(String s) { System.out.println("[VN] " + s); }

	@Override
	public Object start(IApplicationContext c) {
		try {
			Adempiere.startup(false);
			String db = DB.getSQLValueString(null, "SELECT current_database()");
			if (!db.equals(System.getProperty("vn.db"))) throw new IllegalStateException("Sai database: đang nối tới " + db);
			ChayViec v = (ChayViec) Class.forName(System.getProperty("vn.lop")).getDeclaredConstructor().newInstance();
			v.ctx = Env.getCtx();
			v.chay();
			say("HOAN TAT");
			return EXIT_OK;
		} catch (Throwable t) {
			t.printStackTrace();
			say("LOI " + t);
			return 1;
		}
	}

	void login(int client, int org, int user, int role) {
		Env.setContext(ctx, Env.AD_CLIENT_ID, client);
		Env.setContext(ctx, Env.AD_ORG_ID, org);
		Env.setContext(ctx, Env.AD_USER_ID, user);
		Env.setContext(ctx, Env.AD_ROLE_ID, role);
		Env.setContext(ctx, Env.LANGUAGE, client == 0 ? "en_US" : "vi_VN");
		MRole.getDefault(ctx, true);
	}

	int tenant() {
		int client = DB.getSQLValueEx(null, "SELECT AD_Client_ID FROM AD_Client WHERE Name=?", System.getProperty("vn.tenant"));
		if (client <= 0) throw new IllegalStateException("Không thấy tenant " + System.getProperty("vn.tenant"));
		return client;
	}
}
