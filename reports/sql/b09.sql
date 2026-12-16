-- Bản thuyết minh B09-DN. Phần số lấy từ sổ cái qua cùng cách xếp tài khoản với B01, B02; phần lời lấy từ cửa sổ "Nội dung thuyết minh B09".
DROP TABLE IF EXISTS vn_fs_tm_muc, vn_fs_tm_dong, vn_fs_tm_loi;
CREATE TABLE vn_fs_tm_muc (muc text PRIMARY KEY, thu_tu int, kieu text, bao_cao text, ma text, ten text);
CREATE TABLE vn_fs_tm_dong (muc text, thu_tu int, dau_tk text, ten text, PRIMARY KEY (muc, dau_tk));
CREATE TABLE vn_fs_tm_loi (muc text PRIMARY KEY, noi_dung text);

-- Ngày đáo hạn và giá trị thị trường từ plugin đầu tư (không có plugin thì rỗng). Giá cũ hơn 10 ngày coi như chưa có
CREATE OR REPLACE FUNCTION vn_fs_tm_ck(p_client numeric, p_orgs numeric[], p_ngay date) RETURNS TABLE (sp numeric, dao_han date, gia_tri numeric) LANGUAGE plpgsql STABLE AS $$
BEGIN
  IF to_regclass('inv_security') IS NOT NULL THEN
    RETURN QUERY EXECUTE 'SELECT s.m_product_id, MAX(s.maturitydate)::date, SUM((SELECT SUM(m.qty) FROM inv_movement m JOIN inv_portfolio p USING (inv_portfolio_id) WHERE m.inv_security_id = s.inv_security_id AND p.portfolioclass = ''T'' AND m.ad_org_id = ANY ($2) AND m.dateacct < $3 + 1)
        * (SELECT g.closeprice FROM inv_price g WHERE g.inv_security_id = s.inv_security_id AND g.isactive = ''Y'' AND g.pricedate < $3 + 1 AND g.pricedate >= $3 - 10 ORDER BY g.pricedate DESC LIMIT 1))
      FROM inv_security s WHERE s.ad_client_id = $1 AND s.m_product_id > 0 GROUP BY s.m_product_id' USING p_client, p_orgs, p_ngay;
  END IF;
END $$;

-- Số dư đến một ngày, xếp vào mã B01 đúng như vn_fs_b01_val nhưng giữ chi tiết tài khoản, đối tượng, mã hàng/chứng khoán
CREATE OR REPLACE FUNCTION vn_fs_tm_du(p_client numeric, p_schema numeric, p_orgs numeric[], p_ngay date) RETURNS TABLE (ma text, tk text, dt numeric, sp numeric, so numeric) LANGUAGE sql STABLE AS $$
  WITH f AS (SELECT * FROM vn_fs_fact(p_client, p_schema, p_orgs, p_ngay) WHERE loai_tk <> 'M'),
  g AS (SELECT m.ma_no, m.ma_co, f.tk, f.doitac, f.sp, SUM(f.no_ - f.co) AS du,
      CASE m.tach WHEN 'DT' THEN f.tk || '/' || f.doitac WHEN 'TK' THEN f.tk WHEN 'NB' THEN 'NB' ELSE '' END AS nhom
      FROM f JOIN LATERAL (SELECT * FROM vn_fs_acct a WHERE a.bao_cao = 'B01' AND f.tk LIKE a.dau_tk || '%' ORDER BY length(a.dau_tk) DESC LIMIT 1) m ON true
      WHERE f.loai_tk NOT IN ('E', 'R') GROUP BY 1, 2, 3, 4, 5, 7),
  t AS (SELECT g.*, SUM(du) OVER (PARTITION BY ma_no, ma_co, nhom) AS tong FROM g),
  x AS (SELECT CASE WHEN tong >= 0 THEN ma_no ELSE ma_co END AS ma, t.* FROM t WHERE NOT (nhom = 'NB' AND tong = 0))
  SELECT CASE WHEN x.ma = '123' AND c.dao_han > p_ngay + interval '12 months' THEN '265' ELSE x.ma END, x.tk, x.doitac, x.sp, CASE WHEN x.ma < '300' THEN du ELSE -du END
  FROM x LEFT JOIN vn_fs_tm_ck(p_client, p_orgs, p_ngay) c ON c.sp = x.sp AND x.ma = '123' WHERE du <> 0
  UNION ALL SELECT '420', '421', 0, 0, COALESCE(SUM(co - no_), 0) FROM f WHERE loai_tk IN ('E', 'R')
$$;

-- Hóa đơn còn nợ và đã quá hạn tại một ngày, quy ra VND
CREATE OR REPLACE FUNCTION vn_fs_tm_qua_han(p_client numeric, p_orgs numeric[], p_ngay date, p_ban text) RETURNS TABLE (dt numeric, so numeric) LANGUAGE sql STABLE AS $$
  SELECT i.c_bpartner_id, SUM(currencybase(invoiceopentodate(i.c_invoice_id, NULL, p_ngay), i.c_currency_id, i.dateacct, i.ad_client_id, i.ad_org_id))
  FROM c_invoice i WHERE i.ad_client_id = p_client AND i.ad_org_id = ANY (p_orgs) AND i.issotrx = p_ban AND i.docstatus IN ('CO', 'CL') AND i.dateacct < p_ngay + 1
    AND paymenttermduedate(i.c_paymentterm_id, i.dateinvoiced)::date < p_ngay
  GROUP BY 1 HAVING SUM(invoiceopentodate(i.c_invoice_id, NULL, p_ngay)) <> 0
$$;

-- Lời thuyết minh của tenant; chưa khai thì dùng lời mẫu
CREATE OR REPLACE FUNCTION vn_fs_tm_noi_dung(p_client numeric) RETURNS TABLE (muc text, o int, noi_dung text) LANGUAGE plpgsql STABLE AS $$
BEGIN
  IF to_regclass('vn_fs_note') IS NULL THEN RETURN QUERY SELECT l.muc, 1, l.noi_dung FROM vn_fs_tm_loi l;
  ELSE RETURN QUERY EXECUTE 'SELECT value::text, (row_number() OVER (PARTITION BY value ORDER BY vn_fs_note_id))::int, textmsg::text FROM vn_fs_note WHERE ad_client_id = $1 AND isactive = ''Y''' USING p_client; END IF;
END $$;

CREATE OR REPLACE FUNCTION vn_fs_tm_thay(p_client numeric, p_loi text, p_from date, p_to date) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT replace(replace(replace(replace(replace(p_loi, '{TU}', to_char(p_from, 'DD/MM/YYYY')), '{DEN}', to_char(p_to, 'DD/MM/YYYY')), '{NAM}', to_char(p_to, 'YYYY')),
    '{CONG_TY_CON}', COALESCE(string_agg('- ' || name || COALESCE(': ' || description, ''), E'\n' ORDER BY ad_org_id) FILTER (WHERE description ILIKE 'Công ty con%'), '- Không có')),
    '{DON_VI}', COALESCE(string_agg('- ' || name || COALESCE(': ' || description, ''), E'\n' ORDER BY ad_org_id) FILTER (WHERE description IS NULL OR description NOT ILIKE 'Công ty con%'), '- Không có'))
  FROM ad_org WHERE ad_client_id = p_client AND isactive = 'Y' AND issummary = 'N'
$$;

-- Các dòng của bản thuyết minh. kieu: P phần, M mục, L lời, X lời còn thiếu, H tiêu đề bảng, D dòng, C dòng con, T tổng
CREATE OR REPLACE FUNCTION vn_fs_b09_dong(p_client numeric, p_schema numeric, p_orgs numeric[], p_role numeric, p_user numeric, p_org text, p_from date, p_to date)
RETURNS TABLE (thu_tu int, o1 int, o2 int, o3 int, muc text, kieu text, cot int, ten text, c1 numeric, c2 numeric, c3 numeric, c4 numeric, c5 numeric, c6 numeric) LANGUAGE plpgsql STABLE AS $$
DECLARE dn date := date_trunc('year', p_to)::date; f2 date := (p_from - interval '1 year')::date; t2 date := (p_to - interval '1 year')::date;
BEGIN
  IF p_to = (date_trunc('month', p_to) + interval '1 month - 1 day')::date THEN t2 := (date_trunc('month', t2) + interval '1 month - 1 day')::date; END IF;
  RETURN QUERY
  WITH b AS MATERIALIZED (SELECT u.ma, u.tk, u.dt, u.sp, SUM(u.cuoi) AS cuoi, SUM(u.dau) AS dau FROM
      (SELECT x.ma, x.tk, x.dt, x.sp, x.so AS cuoi, 0::numeric AS dau FROM vn_fs_tm_du(p_client, p_schema, p_orgs, p_to) x
       UNION ALL SELECT x.ma, x.tk, x.dt, x.sp, 0, x.so FROM vn_fs_tm_du(p_client, p_schema, p_orgs, dn - 1) x) u GROUP BY 1, 2, 3, 4),
  f AS MATERIALIZED (SELECT * FROM vn_fs_fact(p_client, p_schema, p_orgs, p_to) q WHERE q.loai_tk <> 'M'),
  k AS MATERIALIZED (SELECT a.ma_no AS ma, f.tk, SUM(CASE WHEN a.ma_no IN ('01', '22', '31') THEN f.co - f.no_ ELSE f.no_ - f.co END) FILTER (WHERE f.ngay >= p_from) AS nay,
      SUM(CASE WHEN a.ma_no IN ('01', '22', '31') THEN f.co - f.no_ ELSE f.no_ - f.co END) FILTER (WHERE f.ngay BETWEEN f2 AND t2) AS truoc
      FROM f JOIN LATERAL (SELECT * FROM vn_fs_acct z WHERE z.bao_cao = 'B02' AND f.tk LIKE z.dau_tk || '%' ORDER BY length(z.dau_tk) DESC LIMIT 1) a ON true
      WHERE NOT f.ketchuyen GROUP BY 1, 2),
  -- bảng theo tài khoản: g = giá trị, p = dự phòng
  tk0 AS (SELECT m.muc, m.kieu, b.tk, b.ma, b.cuoi, b.dau, b.ma IN ('122', '124', '136', '142', '264', '266') AS dp FROM vn_fs_tm_muc m JOIN b ON m.bao_cao = 'B01' AND b.ma = ANY (string_to_array(m.ma, ' ')) WHERE m.kieu IN ('TK2', 'TK4')
    UNION ALL SELECT m.muc, m.kieu, k.tk, k.ma, COALESCE(k.nay, 0), COALESCE(k.truoc, 0), false FROM vn_fs_tm_muc m JOIN k ON m.kieu = 'KQ2' AND k.ma = ANY (string_to_array(m.ma, ' '))),
  tk1 AS (SELECT t.muc, t.kieu, COALESCE(d.thu_tu, 900) AS o, COALESCE(d.ten, (SELECT e.name::text FROM c_elementvalue e JOIN c_acctschema_element s ON s.c_element_id = e.c_element_id AND s.elementtype = 'AC' AND s.c_acctschema_id = p_schema WHERE e.value = t.tk LIMIT 1), t.tk) AS ten,
      SUM(t.cuoi) FILTER (WHERE NOT t.dp) AS gc, SUM(t.cuoi) FILTER (WHERE t.dp) AS pc, SUM(t.dau) FILTER (WHERE NOT t.dp) AS gd, SUM(t.dau) FILTER (WHERE t.dp) AS pd, MIN(t.tk) AS tk
      FROM tk0 t LEFT JOIN LATERAL (SELECT * FROM vn_fs_tm_dong z WHERE z.muc = t.muc AND t.tk LIKE z.dau_tk || '%' ORDER BY length(z.dau_tk) DESC LIMIT 1) d ON true GROUP BY 1, 2, 3, 4),
  -- bảng theo đối tượng: nêu tên đối tượng từ 10% trở lên
  dt0 AS (SELECT m.muc, m.kieu, b.dt, COALESCE(SUM(b.cuoi) FILTER (WHERE b.ma <> '136'), 0) AS gc, SUM(b.cuoi) FILTER (WHERE b.ma = '136') AS pc, COALESCE(SUM(b.dau) FILTER (WHERE b.ma <> '136'), 0) AS gd, SUM(b.dau) FILTER (WHERE b.ma = '136') AS pd
      FROM vn_fs_tm_muc m JOIN b ON m.kieu IN ('DT2', 'DT4') AND b.ma = ANY (string_to_array(m.ma, ' ')) GROUP BY 1, 2, 3
    UNION ALL SELECT m.muc, m.kieu, q.dt, SUM(q.cuoi), NULL, SUM(q.dau), NULL FROM vn_fs_tm_muc m JOIN LATERAL (
      SELECT x.dt, x.so AS cuoi, 0::numeric AS dau FROM vn_fs_tm_qua_han(p_client, p_orgs, p_to, CASE m.kieu WHEN 'QHT' THEN 'Y' ELSE 'N' END) x
      UNION ALL SELECT x.dt, 0, x.so FROM vn_fs_tm_qua_han(p_client, p_orgs, dn - 1, CASE m.kieu WHEN 'QHT' THEN 'Y' ELSE 'N' END) x) q ON true WHERE m.kieu IN ('QHT', 'QHP') GROUP BY 1, 2, 3),
  dt9 AS (SELECT d.*, d.dt = 0 OR abs(d.gc) >= 0.1 * abs(SUM(d.gc) OVER w) AND d.gc <> 0 OR abs(d.gd) >= 0.1 * abs(SUM(d.gd) OVER w) AND d.gd <> 0 AS rieng FROM dt0 d WINDOW w AS (PARTITION BY d.muc)),
  dt1 AS (SELECT d.muc, d.kieu, d.dt, d.gc, d.pc, d.gd, d.pd, d.rieng OR COUNT(*) FILTER (WHERE NOT d.rieng) OVER (PARTITION BY d.muc) = 1 AS rieng FROM dt9 d WHERE d.gc <> 0 OR d.gd <> 0 OR COALESCE(d.pc, 0) <> 0 OR COALESCE(d.pd, 0) <> 0),
  dt2 AS (SELECT d.muc, d.kieu, CASE WHEN NOT d.rieng THEN 2 WHEN d.dt = 0 THEN 3 ELSE 1 END AS o, CASE WHEN NOT d.rieng THEN 'Các đối tượng khác' WHEN d.dt = 0 THEN 'Chưa ghi đối tượng' ELSE (SELECT p.name::text FROM c_bpartner p WHERE p.c_bpartner_id = d.dt) END AS ten,
      SUM(d.gc) AS gc, SUM(d.pc) AS pc, SUM(d.gd) AS gd, SUM(d.pd) AS pd FROM dt1 d GROUP BY 1, 2, 3, 4),
  -- chứng khoán kinh doanh theo mã. Giá trị hợp lý: giá thị trường nếu có, không thì suy từ dự phòng đã trích
  ck0 AS (SELECT b.sp, COALESCE(MIN(b.tk) FILTER (WHERE b.ma = '121'), '9999') AS tk, COALESCE(SUM(b.cuoi) FILTER (WHERE b.ma = '121'), 0) AS gc, COALESCE(SUM(b.cuoi) FILTER (WHERE b.ma = '122'), 0) AS pc,
      COALESCE(SUM(b.dau) FILTER (WHERE b.ma = '121'), 0) AS gd, COALESCE(SUM(b.dau) FILTER (WHERE b.ma = '122'), 0) AS pd FROM b WHERE b.ma IN ('121', '122') GROUP BY 1),
  ck9 AS (SELECT c.*, CASE WHEN c.gc = 0 THEN 0 ELSE COALESCE(x.gia_tri, CASE WHEN c.pc <> 0 THEN c.gc + c.pc END) END AS hc, CASE WHEN c.gd = 0 THEN 0 ELSE COALESCE(y.gia_tri, CASE WHEN c.pd <> 0 THEN c.gd + c.pd END) END AS hd,
      c.gc >= 0.1 * SUM(c.gc) OVER w AND c.gc <> 0 OR c.gd >= 0.1 * SUM(c.gd) OVER w AND c.gd <> 0 AS rieng
      FROM ck0 c LEFT JOIN vn_fs_tm_ck(p_client, p_orgs, p_to) x ON x.sp = c.sp LEFT JOIN vn_fs_tm_ck(p_client, p_orgs, dn - 1) y ON y.sp = c.sp WHERE c.gc <> 0 OR c.pc <> 0 OR c.gd <> 0 OR c.pd <> 0 WINDOW w AS (PARTITION BY c.tk)),
  ck1 AS (SELECT c.sp, c.tk, c.gc, c.pc, c.gd, c.pd, c.hc, c.hd, c.rieng OR COUNT(*) FILTER (WHERE NOT c.rieng) OVER (PARTITION BY c.tk) = 1 AS rieng FROM ck9 c),
  ck2 AS (SELECT c.tk, 0 AS o, CASE c.tk WHEN '1211' THEN 'Tổng giá trị cổ phiếu' WHEN '1212' THEN 'Tổng giá trị trái phiếu' WHEN '9999' THEN 'Dự phòng chưa ghi mã chứng khoán' ELSE 'Các khoản đầu tư khác' END AS ten, c.gc, c.hc, c.pc, c.gd, c.hd, c.pd FROM ck1 c
    UNION ALL SELECT c.tk, CASE WHEN c.rieng THEN 1 ELSE 2 END, CASE WHEN c.rieng THEN COALESCE((SELECT p.name::text FROM m_product p WHERE p.m_product_id = c.sp AND c.sp > 0), 'Chưa ghi mã') ELSE 'Các mã khác' END, c.gc, c.hc, c.pc, c.gd, c.hd, c.pd FROM ck1 c WHERE c.tk <> '9999'),
  ck3 AS (SELECT c.tk, c.o, c.ten, SUM(c.gc) gc, CASE WHEN bool_and(c.hc IS NOT NULL) THEN SUM(c.hc) END hc, SUM(c.pc) pc, SUM(c.gd) gd, CASE WHEN bool_and(c.hd IS NOT NULL) THEN SUM(c.hd) END hd, SUM(c.pd) pd FROM ck2 c GROUP BY 1, 2, 3),
  -- đầu tư giữ đến đáo hạn: ngắn hạn/dài hạn, rồi từng khoản
  ht AS (SELECT b.ma, b.tk, b.sp, b.cuoi, b.dau FROM b WHERE b.ma IN ('123', '265')),
  -- tăng giảm: tài sản tính theo bên Nợ, nợ phải trả theo bên Có
  ro0 AS (SELECT m.muc, b.tk, b.dau * CASE WHEN m.muc = 'V.19a' AND b.ma = '163' THEN -1 ELSE 1 END AS dau, 0::numeric AS tang, 0::numeric AS giam, b.cuoi * CASE WHEN m.muc = 'V.19a' AND b.ma = '163' THEN -1 ELSE 1 END AS cuoi FROM vn_fs_tm_muc m JOIN b ON m.kieu = 'ROLL' AND b.ma = ANY (string_to_array(m.ma, ' '))
    UNION ALL SELECT m.muc, f.tk, 0, CASE WHEN f.tk ~ '^(214|215122|2295)' THEN -f.co WHEN f.tk < '3' AND m.muc <> 'V.19a' THEN f.no_ ELSE f.co END, CASE WHEN f.tk ~ '^(214|215122|2295)' THEN -f.no_ WHEN f.tk < '3' AND m.muc <> 'V.19a' THEN f.co ELSE f.no_ END, 0
      FROM f JOIN LATERAL (SELECT * FROM vn_fs_acct z WHERE z.bao_cao = 'B01' AND f.tk LIKE z.dau_tk || '%' ORDER BY length(z.dau_tk) DESC LIMIT 1) a ON true JOIN vn_fs_tm_muc m ON m.kieu = 'ROLL' AND (a.ma_no = ANY (string_to_array(m.ma, ' ')) OR a.ma_co = ANY (string_to_array(m.ma, ' '))) WHERE f.ngay >= dn),
  ro1 AS (SELECT r.muc, COALESCE(d.thu_tu, 900) AS o, COALESCE(d.ten, (SELECT e.name::text FROM c_elementvalue e JOIN c_acctschema_element s ON s.c_element_id = e.c_element_id AND s.elementtype = 'AC' AND s.c_acctschema_id = p_schema WHERE e.value = r.tk LIMIT 1), r.tk) AS ten, MIN(r.tk) AS tk, SUM(r.dau) dau, SUM(r.tang) tang, SUM(r.giam) giam, SUM(r.cuoi) cuoi
      FROM ro0 r LEFT JOIN LATERAL (SELECT * FROM vn_fs_tm_dong z WHERE z.muc = r.muc AND r.tk LIKE z.dau_tk || '%' ORDER BY length(z.dau_tk) DESC LIMIT 1) d ON true GROUP BY 1, 2, 3),
  -- vốn chủ sở hữu: cột 1 vốn góp, 2 thặng dư, 3 tỷ giá, 4 lợi nhuận và quỹ, 5 khác
  vo AS (SELECT CASE WHEN f.loai_tk IN ('E', 'R') OR f.tk LIKE '421%' THEN 4 WHEN f.tk LIKE '4111%' THEN 1 WHEN f.tk LIKE '4112%' THEN 2 WHEN f.tk LIKE '413%' THEN 3 ELSE 5 END AS c,
      f.loai_tk IN ('E', 'R') AS lai, f.ngay, f.no_, f.co, f.ketchuyen FROM f WHERE f.loai_tk IN ('E', 'R') OR f.tk LIKE '4%'),
  v1 AS (SELECT n.o, n.ten, n.kieu, v.c, SUM(CASE n.o % 10
        WHEN 0 THEN CASE WHEN v.ngay < n.tu THEN v.co - v.no_ END
        WHEN 1 THEN CASE WHEN v.c <> 4 AND v.ngay BETWEEN n.tu AND n.den THEN v.co END
        WHEN 2 THEN CASE WHEN v.lai AND NOT v.ketchuyen AND v.ngay BETWEEN n.tu AND n.den THEN v.co - v.no_ END
        WHEN 3 THEN CASE WHEN v.c = 4 AND NOT v.lai AND NOT v.ketchuyen AND v.ngay BETWEEN n.tu AND n.den THEN v.co END
        WHEN 4 THEN CASE WHEN v.c <> 4 AND v.ngay BETWEEN n.tu AND n.den THEN -v.no_ END
        ELSE CASE WHEN v.c = 4 AND NOT v.lai AND NOT v.ketchuyen AND v.ngay BETWEEN n.tu AND n.den THEN -v.no_ END END) AS so
      FROM (SELECT y.o + l.o AS o, replace(l.ten, '%', y.ten) AS ten, l.kieu, y.tu, y.den FROM (VALUES (0, 'năm trước', (dn - interval '1 year')::date, dn - 1), (10, 'năm nay', dn, p_to)) y(o, ten, tu, den)
          CROSS JOIN (VALUES (0, 'Số dư đầu %', 'T'), (1, 'Tăng vốn trong %', 'D'), (2, 'Lãi (lỗ) trong %', 'D'), (3, 'Tăng khác', 'D'), (4, 'Giảm vốn trong %', 'D'), (5, 'Giảm khác (chia cổ tức, trích quỹ...)', 'D')) l(o, ten, kieu)
        UNION ALL SELECT 20, 'Số dư cuối kỳ', 'T', p_to + 1, p_to) n LEFT JOIN vo v ON true GROUP BY 1, 2, 3, 4),
  v2 AS (SELECT v.o, v.ten, v.kieu, SUM(v.so) FILTER (WHERE v.c = 1) a1, SUM(v.so) FILTER (WHERE v.c = 2) a2, SUM(v.so) FILTER (WHERE v.c = 3) a3, SUM(v.so) FILTER (WHERE v.c = 4) a4, SUM(v.so) FILTER (WHERE v.c = 5) a5, SUM(v.so) a6 FROM v1 v GROUP BY 1, 2, 3),
  ct AS (SELECT m.muc, l.thu_tu AS o, regexp_replace(regexp_replace(l.ten, '^\d+\. ', ''), ' \(.*$', '') AS ten, l.nay, l.truoc FROM (SELECT 'B02' AS bc, q.* FROM vn_fs_baocao('B02', p_client, p_schema, p_role, p_user, p_org, p_from, p_to, 'N') q UNION ALL SELECT 'B03', q.* FROM vn_fs_baocao('B03', p_client, p_schema, p_role, p_user, p_org, p_from, p_to, 'N') q) l
      JOIN vn_fs_tm_muc m ON m.kieu = 'CT2' AND m.bao_cao = l.bc AND l.ma = ANY (string_to_array(m.ma, ' '))),
  r AS ( -- gom mọi bảng về cùng một dạng
    SELECT t.muc, 1 AS o1, t.o AS o2, t.ten, 'D' AS kieu, CASE WHEN t.kieu = 'TK4' THEN 4 ELSE 2 END AS cot, t.gc AS c1, CASE WHEN t.kieu = 'TK4' THEN t.pc ELSE t.gd END AS c2, CASE WHEN t.kieu = 'TK4' THEN t.gd END AS c3, CASE WHEN t.kieu = 'TK4' THEN t.pd END AS c4, NULL::numeric AS c5, NULL::numeric AS c6, t.tk AS khoa
      FROM tk1 t WHERE COALESCE(t.gc, 0) <> 0 OR COALESCE(t.pc, 0) <> 0 OR COALESCE(t.gd, 0) <> 0 OR COALESCE(t.pd, 0) <> 0
    UNION ALL SELECT d.muc, 1, d.o, d.ten, 'D', CASE WHEN d.kieu = 'DT4' THEN 4 ELSE 2 END, d.gc, CASE WHEN d.kieu = 'DT4' THEN d.pc ELSE d.gd END, CASE WHEN d.kieu = 'DT4' THEN d.gd END, CASE WHEN d.kieu = 'DT4' THEN d.pd END, NULL, NULL, to_char(1e15 - abs(d.gc), '0000000000000000') FROM dt2 d
      WHERE d.gc <> 0 OR d.gd <> 0 OR COALESCE(d.pc, 0) <> 0 OR COALESCE(d.pd, 0) <> 0
    UNION ALL SELECT 'V.2a', c.tk::int, c.o, c.ten, CASE WHEN c.o = 0 THEN 'D' ELSE 'C' END, 6, c.gc, c.hc, c.pc, c.gd, c.hd, c.pd, c.ten FROM ck3 c
    UNION ALL SELECT 'V.2b', h.ma::int, 0, CASE h.ma WHEN '123' THEN 'Ngắn hạn' ELSE 'Dài hạn' END, 'D', 4, SUM(h.cuoi), NULL, SUM(h.dau), NULL, NULL, NULL, '' FROM ht h GROUP BY h.ma
    UNION ALL SELECT 'V.2b', h.ma::int, 1, CASE WHEN h.tk LIKE '1281%' THEN 'Tiền gửi có kỳ hạn' WHEN h.tk LIKE '1282%' THEN 'Trái phiếu' WHEN h.tk LIKE '1283%' THEN 'Cho vay' ELSE 'Các khoản đầu tư khác' END || COALESCE(': ' || (SELECT p.name FROM m_product p WHERE p.m_product_id = h.sp AND h.sp > 0), ''), 'C', 4, SUM(h.cuoi), NULL, SUM(h.dau), NULL, NULL, NULL, h.tk FROM ht h GROUP BY h.ma, h.tk, h.sp
    UNION ALL SELECT r.muc, 1, r.o, r.ten, 'D', 4, r.dau, r.tang, r.giam, r.cuoi, NULL, NULL, r.tk FROM ro1 r WHERE r.dau <> 0 OR r.tang <> 0 OR r.giam <> 0 OR r.cuoi <> 0
    UNION ALL SELECT 'V.27', 1, v.o, v.ten, v.kieu, 6, COALESCE(v.a1, 0), COALESCE(v.a2, 0), COALESCE(v.a3, 0), COALESCE(v.a4, 0), COALESCE(v.a5, 0), COALESCE(v.a6, 0), '' FROM v2 v WHERE v.kieu = 'T' OR COALESCE(v.a1, v.a2, v.a3, v.a4, v.a5, 0) <> 0 OR COALESCE(v.a6, 0) <> 0
    UNION ALL SELECT c.muc, 1, c.o, c.ten, 'D', 2, c.nay, c.truoc, NULL, NULL, NULL, NULL, '' FROM ct c WHERE c.nay <> 0 OR c.truoc <> 0)
  SELECT m.thu_tu, r.o1, r.o2, (row_number() OVER (PARTITION BY m.thu_tu, r.o1, r.o2 ORDER BY r.khoa, r.ten))::int, r.muc, r.kieu, r.cot, r.ten, r.c1, r.c2, r.c3, r.c4, r.c5, r.c6 FROM r JOIN vn_fs_tm_muc m ON m.muc = r.muc
  UNION ALL -- dòng cộng; giá trị hợp lý chỉ cộng khi biết đủ
  SELECT m.thu_tu, 9999999, 0, 0, r.muc, 'T', MAX(r.cot), CASE WHEN r.muc IN ('V.9', 'V.12', 'V.13') THEN 'Giá trị còn lại' ELSE 'Cộng' END, COALESCE(SUM(r.c1), 0), CASE WHEN r.muc <> 'V.2a' OR bool_and(r.c2 IS NOT NULL) THEN COALESCE(SUM(r.c2), 0) END, COALESCE(SUM(r.c3), 0), COALESCE(SUM(r.c4), 0),
      CASE WHEN r.muc <> 'V.2a' OR bool_and(r.c5 IS NOT NULL) THEN COALESCE(SUM(r.c5), 0) END, COALESCE(SUM(r.c6), 0)
  FROM r JOIN vn_fs_tm_muc m ON m.muc = r.muc WHERE r.kieu = 'D' AND m.kieu NOT IN ('CT2', 'VCSH') GROUP BY m.thu_tu, r.muc;
END $$;

-- Mục thuyết minh dẫn tới từ một chỉ tiêu của B01, B02, B03 (in ở cột "Thuyết minh")
CREATE OR REPLACE FUNCTION vn_fs_tm_dan(p_bc text, p_ma text) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT muc FROM vn_fs_tm_muc WHERE bao_cao = p_bc AND (p_ma = ANY (string_to_array(ma, ' ')) OR (p_ma IN ('411a', '411b', '420a', '420b') AND muc = 'V.27')) ORDER BY thu_tu LIMIT 1
$$;

-- Bản thuyết minh hoàn chỉnh: ghép lời, tiêu đề bảng và cảnh báo khi số lệch B01/B02
CREATE OR REPLACE FUNCTION vn_fs_b09(p_client numeric, p_schema numeric, p_role numeric, p_user numeric, p_org text, p_from date, p_to date, p_hide text)
RETURNS TABLE (stt int, muc text, kieu text, cot int, ten text, c1 numeric, c2 numeric, c3 numeric, c4 numeric, c5 numeric, c6 numeric, h1 text, h2 text, h3 text, h4 text, h5 text, h6 text, canhbao text) LANGUAGE plpgsql STABLE AS $$
DECLARE o numeric[] := vn_fs_orgs(p_client, p_role, p_user, p_org); nam boolean := to_char(p_from, 'DDMM') = '0101' AND to_char(p_to, 'DDMM') = '3112'; cc text; nn text; nt text;
BEGIN
  IF p_from > p_to THEN RAISE EXCEPTION 'Từ ngày phải trước đến ngày'; END IF;
  IF date_trunc('year', p_from) <> date_trunc('year', p_to) THEN RAISE EXCEPTION 'Thuyết minh chỉ lập trong một năm tài chính'; END IF;
  cc := CASE WHEN nam THEN 'Cuối năm' ELSE 'Cuối kỳ' END; nn := CASE WHEN nam THEN 'Năm nay' ELSE 'Kỳ này' END; nt := CASE WHEN nam THEN 'Năm trước' ELSE 'Cùng kỳ năm trước' END;
  RETURN QUERY
  WITH d AS MATERIALIZED (SELECT * FROM vn_fs_b09_dong(p_client, p_schema, o, p_role, p_user, p_org, p_from, p_to)),
  loi AS MATERIALIZED (SELECT x.muc, x.o, vn_fs_tm_thay(p_client, x.noi_dung, p_from, p_to) AS nd FROM vn_fs_tm_noi_dung(p_client) x WHERE btrim(COALESCE(x.noi_dung, '')) <> ''),
  bc AS MATERIALIZED (SELECT 'B01' AS b, q.ma, q.nay, q.truoc, q.canhbao FROM vn_fs_baocao('B01', p_client, p_schema, p_role, p_user, p_org, p_from, p_to, 'N') q UNION ALL SELECT 'B02', q.ma, q.nay, q.truoc, q.canhbao FROM vn_fs_baocao('B02', p_client, p_schema, p_role, p_user, p_org, p_from, p_to, 'N') q),
  -- số cuối/đầu của từng mục so với tổng các mã tương ứng trên báo cáo
  so AS (SELECT m.muc, m.ten,
      COALESCE((SELECT CASE m.kieu WHEN 'ROLL' THEN t.c4 WHEN 'VCSH' THEN t.c6 WHEN 'CK6' THEN t.c1 + t.c3 WHEN 'TK4' THEN t.c1 + t.c2 WHEN 'DT4' THEN t.c1 + t.c2 WHEN 'HTM4' THEN t.c1 + t.c2 ELSE t.c1 END FROM d t WHERE t.muc = m.muc AND t.kieu = 'T' ORDER BY t.o2 DESC LIMIT 1), 0) AS a,
      COALESCE((SELECT CASE m.kieu WHEN 'ROLL' THEN t.c1 WHEN 'VCSH' THEN t.c6 WHEN 'CK6' THEN t.c4 + t.c6 WHEN 'TK4' THEN t.c3 + t.c4 WHEN 'DT4' THEN t.c3 + t.c4 WHEN 'HTM4' THEN t.c3 + t.c4 ELSE t.c2 END FROM d t WHERE t.muc = m.muc AND t.kieu = 'T' AND (m.kieu <> 'VCSH' OR t.o2 = 10) LIMIT 1), 0) AS b,
      (SELECT SUM(bc.nay * CASE WHEN m.muc = 'V.19a' AND bc.ma = '163' THEN -1 ELSE 1 END) FROM bc WHERE bc.b = m.bao_cao AND bc.ma = ANY (string_to_array(m.ma, ' '))) AS a0,
      (SELECT SUM(bc.truoc * CASE WHEN m.muc = 'V.19a' AND bc.ma = '163' THEN -1 ELSE 1 END) FROM bc WHERE bc.b = m.bao_cao AND bc.ma = ANY (string_to_array(m.ma, ' '))) AS b0,
      (SELECT SUM(t.c1 + t.c2 - t.c3 - t.c4) FROM d t WHERE t.muc = m.muc AND m.kieu = 'ROLL' AND t.kieu = 'T') AS cuon
      FROM vn_fs_tm_muc m WHERE m.ma <> '' AND m.kieu <> 'CT2'),
  cb AS (SELECT concat_ws(' ', (SELECT 'Số thuyết minh lệch báo cáo ở mục ' || string_agg(so.muc, ', ') || '.' FROM so WHERE abs(so.a - so.a0) > 5 OR abs(so.b - so.b0) > 5 OR abs(COALESCE(so.cuon, 0)) > 5 HAVING COUNT(*) > 0),
      (SELECT string_agg(DISTINCT NULLIF(btrim(bc.canhbao), ''), ' ') FROM bc), (SELECT 'Còn ' || COUNT(*) || ' mục cần bổ sung lời, in màu đỏ.' FROM loi JOIN vn_fs_tm_muc q ON q.muc = loi.muc WHERE loi.nd LIKE '%[Cần bổ sung%' AND (q.kieu = 'LOI' OR EXISTS (SELECT 1 FROM d WHERE d.muc = loi.muc)) HAVING COUNT(*) > 0)) AS s),
  hien AS (SELECT m.*, EXISTS (SELECT 1 FROM d WHERE d.muc = m.muc) AS co_so, EXISTS (SELECT 1 FROM loi WHERE loi.muc = m.muc) AS co_loi FROM vn_fs_tm_muc m),
  z AS (
    SELECT m.thu_tu, -2 AS o1, 0 AS o2, 0 AS o3, m.muc, CASE m.kieu WHEN 'PHAN' THEN 'P' ELSE 'M' END AS kieu, 0 AS cot, m.ten, NULL::numeric AS c1, NULL::numeric AS c2, NULL::numeric AS c3, NULL::numeric AS c4, NULL::numeric AS c5, NULL::numeric AS c6, NULL::text[] AS h FROM hien m
      WHERE m.kieu = 'PHAN' OR m.co_so OR (m.kieu = 'LOI' AND m.co_loi) OR COALESCE(p_hide, 'N') <> 'Y'
    UNION ALL SELECT m.thu_tu, -1, 0, 0, m.muc, 'L', 0, 'Không phát sinh số liệu.', NULL, NULL, NULL, NULL, NULL, NULL, NULL FROM hien m WHERE m.kieu <> 'PHAN' AND NOT m.co_so AND NOT (m.kieu = 'LOI' AND m.co_loi) AND COALESCE(p_hide, 'N') <> 'Y'
    UNION ALL SELECT m.thu_tu, -1, 0, 0, m.muc, 'H', CASE WHEN m.kieu IN ('CK6', 'VCSH') THEN 6 WHEN m.kieu IN ('TK4', 'DT4', 'HTM4', 'ROLL') THEN 4 ELSE 2 END, CASE WHEN m.kieu IN ('DT2', 'DT4', 'QHT', 'QHP') THEN 'Đối tượng' ELSE 'Khoản mục' END, NULL, NULL, NULL, NULL, NULL, NULL,
      CASE WHEN m.kieu = 'CK6' THEN ARRAY['Giá gốc ' || lower(cc), 'Giá trị hợp lý ' || lower(cc), 'Dự phòng ' || lower(cc), 'Giá gốc đầu năm', 'Giá trị hợp lý đầu năm', 'Dự phòng đầu năm']
        WHEN m.kieu = 'VCSH' THEN ARRAY['Vốn góp của chủ sở hữu', 'Thặng dư vốn', 'Chênh lệch tỷ giá', 'LNST chưa phân phối', 'Các khoản mục khác', 'Cộng']
        WHEN m.kieu IN ('TK4', 'DT4', 'HTM4') THEN ARRAY[CASE m.kieu WHEN 'DT4' THEN 'Giá trị ghi sổ ' ELSE 'Giá gốc ' END || lower(cc), 'Dự phòng ' || lower(cc), CASE m.kieu WHEN 'DT4' THEN 'Giá trị ghi sổ ' ELSE 'Giá gốc ' END || 'đầu năm', 'Dự phòng đầu năm']
        WHEN m.muc = 'V.19a' THEN ARRAY['Đầu năm', 'Số phải nộp trong kỳ', 'Số đã nộp, đã khấu trừ', cc]
        WHEN m.kieu = 'ROLL' THEN ARRAY['Đầu năm', 'Tăng trong kỳ', 'Giảm trong kỳ', cc]
        WHEN m.bao_cao IN ('B02', 'B03') THEN ARRAY[nn, nt] ELSE ARRAY[cc, 'Đầu năm'] END FROM hien m WHERE m.co_so
    UNION ALL SELECT d.thu_tu, d.o1, d.o2, d.o3, d.muc, d.kieu, d.cot, d.ten, round(d.c1), round(d.c2), round(d.c3), round(d.c4), round(d.c5), round(d.c6), NULL FROM d
    UNION ALL SELECT m.thu_tu, 99999999, l.o, t.n, m.muc, t.k, 0, btrim(t.nd, E' \n\r'), NULL, NULL, NULL, NULL, NULL, NULL, NULL FROM hien m JOIN loi l ON l.muc = m.muc
      CROSS JOIN LATERAL (VALUES (1, 'L', split_part(l.nd, '[Cần bổ sung', 1)), (2, 'X', CASE WHEN l.nd LIKE '%[Cần bổ sung%' THEN substr(l.nd, strpos(l.nd, '[Cần bổ sung')) END)) t(n, k, nd) WHERE btrim(COALESCE(t.nd, ''), E' \n\r') <> '' AND (m.kieu IN ('LOI', 'PHAN') OR m.co_so))
  SELECT (row_number() OVER (ORDER BY z.thu_tu, z.o1, z.o2, z.o3))::int, z.muc, z.kieu, z.cot, z.ten, z.c1, z.c2, z.c3, z.c4, z.c5, z.c6, z.h[1], z.h[2], z.h[3], z.h[4], z.h[5], z.h[6], cb.s FROM z CROSS JOIN cb ORDER BY 1;
END $$;
