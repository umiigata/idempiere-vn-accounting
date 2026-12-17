-- Hàm lấy số cho báo cáo tài chính VN (TT99/2025). Chỉ đọc sổ cái (Fact_Acct), không ghi gì.
-- Chạy lại được. Khai báo chỉ tiêu và tài khoản nằm ở thư mục mau/, nạp vào 3 bảng dưới đây.
DROP TABLE IF EXISTS vn_fs_line, vn_fs_acct, vn_fs_cash;
CREATE TABLE vn_fs_line (bao_cao text, thu_tu int, ma text, ten text, kieu text, cong_thuc text, PRIMARY KEY (bao_cao, thu_tu));
CREATE TABLE vn_fs_acct (bao_cao text, dau_tk text, ma_no text, ma_co text, tach text, PRIMARY KEY (bao_cao, dau_tk));
CREATE TABLE vn_fs_cash (bao_cao text, dau_tk text, loai text, ma_thu text, ma_chi text, PRIMARY KEY (bao_cao, dau_tk));

-- Đơn vị được xem: danh sách người dùng chọn (trống = tất cả), giới hạn theo quyền của vai trò
CREATE OR REPLACE FUNCTION vn_fs_orgs(p_client numeric, p_role numeric, p_user numeric, p_org text) RETURNS numeric[] LANGUAGE sql STABLE AS $$
  SELECT COALESCE(array_agg(o.ad_org_id), '{}') FROM ad_org o LEFT JOIN ad_role r ON r.ad_role_id = p_role
  WHERE o.ad_client_id IN (0, p_client)
    AND (COALESCE(p_org, '') = '' OR o.ad_org_id::text = ANY (string_to_array(replace(p_org, ' ', ''), ',')))
    AND (r.isaccessallorgs = 'Y'
      OR (r.isuseuserorgaccess = 'Y' AND EXISTS (SELECT 1 FROM ad_user_orgaccess a WHERE a.ad_user_id = p_user AND a.ad_org_id = o.ad_org_id AND a.isactive = 'Y'))
      OR (COALESCE(r.isuseuserorgaccess, 'N') = 'N' AND EXISTS (SELECT 1 FROM ad_role_orgaccess a WHERE a.ad_role_id = p_role AND a.ad_org_id = o.ad_org_id AND a.isactive = 'Y')))
$$;

-- Bút toán thực tế của một tenant. ketchuyen = chứng từ kết chuyển cuối kỳ (có dòng tài khoản 911)
DROP FUNCTION IF EXISTS vn_fs_fact(numeric, numeric, numeric[], date); -- kiểu trả về có thể đổi giữa các bản
CREATE FUNCTION vn_fs_fact(p_client numeric, p_schema numeric, p_orgs numeric[], p_to date)
RETURNS TABLE (ngay date, doc text, tbl numeric, rec numeric, tk text, loai_tk text, doitac numeric, no_ numeric, co numeric, ketchuyen boolean, sp numeric) LANGUAGE sql STABLE AS $$
  SELECT f.dateacct::date, f.ad_table_id || '-' || f.record_id, f.ad_table_id, f.record_id, e.value::text, e.accounttype::text, COALESCE(f.c_bpartner_id, 0), f.amtacctdr, f.amtacctcr,
         bool_or(e.value LIKE '911%') OVER (PARTITION BY f.ad_table_id, f.record_id), COALESCE(f.m_product_id, 0)
  FROM fact_acct f JOIN c_elementvalue e ON e.c_elementvalue_id = f.account_id
  WHERE f.ad_client_id = p_client AND f.c_acctschema_id = p_schema AND f.postingtype = 'A' AND f.ad_org_id = ANY (p_orgs) AND f.dateacct < p_to + 1
$$;

-- Trái phiếu nắm giữ đến đáo hạn còn trên 12 tháng (lấy ngày đáo hạn từ plugin đầu tư, không có plugin thì bằng 0)
CREATE OR REPLACE FUNCTION vn_fs_htm_dai_han(p_client numeric, p_orgs numeric[], p_to date) RETURNS numeric LANGUAGE plpgsql STABLE AS $$
DECLARE v numeric := 0;
BEGIN
  IF to_regclass('inv_movement') IS NOT NULL THEN
    EXECUTE 'SELECT COALESCE(SUM(m.costamt + m.purchasedinterestamt), 0) FROM inv_movement m JOIN inv_security s USING (inv_security_id) JOIN inv_portfolio p USING (inv_portfolio_id)
      WHERE m.ad_client_id = $1 AND m.ad_org_id = ANY ($2) AND m.dateacct < $3 + 1 AND p.portfolioclass = ''H'' AND s.maturitydate > $3 + interval ''12 months''' INTO v USING p_client, p_orgs, p_to;
  END IF;
  RETURN v;
END $$;

-- Số của từng chỉ tiêu chi tiết (chưa cộng dòng tổng)
CREATE OR REPLACE FUNCTION vn_fs_b01_val(p_client numeric, p_schema numeric, p_orgs numeric[], p_from date, p_to date) RETURNS TABLE (ma text, so numeric) LANGUAGE sql STABLE AS $$
  WITH f AS (SELECT * FROM vn_fs_fact(p_client, p_schema, p_orgs, p_to) WHERE loai_tk <> 'M'),
  nhom AS (SELECT m.ma_no, m.ma_co, SUM(f.no_ - f.co) AS du FROM f
      JOIN LATERAL (SELECT * FROM vn_fs_acct a WHERE a.bao_cao = 'B01' AND f.tk LIKE a.dau_tk || '%' ORDER BY length(a.dau_tk) DESC LIMIT 1) m ON true
      WHERE f.loai_tk NOT IN ('E', 'R')
      GROUP BY m.ma_no, m.ma_co, CASE m.tach WHEN 'DT' THEN f.tk || '/' || f.doitac WHEN 'TK' THEN f.tk WHEN 'NB' THEN 'NB' ELSE '' END),
  lai AS (SELECT COALESCE(SUM(co - no_), 0) AS tong, COALESCE(SUM(co - no_) FILTER (WHERE ngay >= p_from AND NOT ketchuyen), 0) AS ky FROM f WHERE loai_tk IN ('E', 'R')),
  dh AS (SELECT vn_fs_htm_dai_han(p_client, p_orgs, p_to) AS so),
  x AS (SELECT CASE WHEN du >= 0 THEN ma_no ELSE ma_co END AS ma, du FROM nhom)
  SELECT ma, CASE WHEN ma < '300' THEN du ELSE -du END FROM x
  UNION ALL SELECT '420b', ky FROM lai UNION ALL SELECT '420a', tong - ky FROM lai
  UNION ALL SELECT '265', so FROM dh UNION ALL SELECT '123', -so FROM dh
$$;

CREATE OR REPLACE FUNCTION vn_fs_b02_val(p_client numeric, p_schema numeric, p_orgs numeric[], p_from date, p_to date) RETURNS TABLE (ma text, so numeric) LANGUAGE sql STABLE AS $$
  SELECT m.ma_no, CASE WHEN m.ma_no IN ('01', '22', '31') THEN f.co - f.no_ ELSE f.no_ - f.co END
  FROM vn_fs_fact(p_client, p_schema, p_orgs, p_to) f
  CROSS JOIN (VALUES ('B02'), ('B02X')) b(bc)
  JOIN LATERAL (SELECT * FROM vn_fs_acct a WHERE a.bao_cao = b.bc AND f.tk LIKE a.dau_tk || '%' ORDER BY length(a.dau_tk) DESC LIMIT 1) m ON true
  WHERE f.ngay >= p_from AND NOT f.ketchuyen
$$;

-- Phiếu thu/chi do plugin đầu tư sinh ra mà là dòng tiền đầu tư: mua/bán trái phiếu giữ đến đáo hạn, cổ tức, coupon
CREATE OR REPLACE FUNCTION vn_fs_phieu_dau_tu(p_client numeric) RETURNS TABLE (rec numeric, ma text) LANGUAGE plpgsql STABLE AS $$
BEGIN
  IF to_regclass('inv_trade') IS NOT NULL THEN
    RETURN QUERY EXECUTE 'SELECT t.c_payment_id, CASE t.tradetype WHEN ''B'' THEN ''23'' ELSE ''24'' END FROM inv_trade t JOIN inv_portfolio p USING (inv_portfolio_id) WHERE t.ad_client_id = $1 AND t.c_payment_id > 0 AND p.portfolioclass = ''H''
      UNION ALL SELECT e.c_payment_id, ''27'' FROM inv_event e WHERE e.ad_client_id = $1 AND e.c_payment_id > 0' USING p_client;
  END IF;
END $$;

-- Lưu chuyển tiền tệ gián tiếp. Mỗi bút toán không phải tiền được xếp đúng một chỗ nên tổng luôn bằng biến động tiền:
--  * hoạt động đầu tư/tài chính: chỉ lấy phần đối ứng trực tiếp với tiền
--  * hoạt động kinh doanh: lợi nhuận + biến động số dư, đã bỏ phần phát sinh của đầu tư/tài chính không qua tiền
CREATE OR REPLACE FUNCTION vn_fs_b03_val(p_client numeric, p_schema numeric, p_orgs numeric[], p_from date, p_to date) RETURNS TABLE (ma text, so numeric) LANGUAGE sql STABLE AS $$
  WITH f AS (SELECT f.*, m.loai, m.ma_thu, m.ma_chi, f.co - f.no_ AS v, f.loai_tk IN ('E', 'R') AND f.tk NOT LIKE '821%' AND f.tk NOT LIKE '998%' AS laikt
      FROM vn_fs_fact(p_client, p_schema, p_orgs, p_to) f
      LEFT JOIN LATERAL (SELECT * FROM vn_fs_cash a WHERE a.bao_cao = 'B03' AND f.tk LIKE a.dau_tk || '%' ORDER BY length(a.dau_tk) DESC LIMIT 1) m ON true
      WHERE f.loai_tk <> 'M' AND NOT f.ketchuyen),
  k AS (SELECT f.*, p.ma AS ma_phieu, bool_or(f.loai = 'TIEN') OVER (PARTITION BY f.doc) AS quatien FROM f
      LEFT JOIN vn_fs_phieu_dau_tu(p_client) p ON f.tbl = 335 AND p.rec = f.rec WHERE f.ngay >= p_from),
  n AS (SELECT * FROM k WHERE loai IS DISTINCT FROM 'TIEN'),
  -- chứng từ không qua tiền: tổng phần đầu tư/tài chính/lãi vay phải bỏ khỏi vốn lưu động
  bo AS (SELECT doc, SUM(v) AS s FROM n WHERE NOT quatien AND loai IN ('DT', 'LNDT', 'LNVAY') GROUP BY doc HAVING SUM(v) <> 0),
  w AS (SELECT n.doc, SUM(abs(n.v)) AS w FROM n JOIN bo USING (doc) WHERE n.loai = 'VLD' AND sign(n.v) = -sign(bo.s) GROUP BY n.doc)
  SELECT '01', v FROM n WHERE laikt
  UNION ALL SELECT CASE loai WHEN 'LNVAY' THEN '06' ELSE '05' END, -v FROM n WHERE laikt AND (loai IN ('LNDT', 'LNVAY') OR (quatien AND ma_phieu IS NOT NULL))
  UNION ALL SELECT COALESCE(ma_phieu, CASE WHEN v >= 0 THEN ma_thu ELSE ma_chi END), v FROM n WHERE quatien AND (ma_phieu IS NOT NULL OR loai IN ('DT', 'LNDT', 'LNVAY'))
  UNION ALL SELECT n.ma_thu, n.v + CASE WHEN w.w > 0 AND sign(n.v) = -sign(bo.s) THEN bo.s * abs(n.v) / w.w ELSE 0 END FROM n LEFT JOIN bo USING (doc) LEFT JOIN w USING (doc)
    WHERE n.loai = 'VLD' AND NOT (n.quatien AND n.ma_phieu IS NOT NULL)
  UNION ALL SELECT '07', bo.s FROM bo LEFT JOIN w USING (doc) WHERE w.w IS NULL
  UNION ALL SELECT '60', -v FROM f WHERE loai = 'TIEN' AND ngay < p_from
$$;

-- Cộng dòng tổng theo công thức rồi trả về bảng hai cột số
CREATE OR REPLACE FUNCTION vn_fs_tinh(p_bc text, p_so jsonb) RETURNS jsonb LANGUAGE plpgsql STABLE AS $$
DECLARE r record; kq jsonb := p_so; v numeric; lan int; m text[];
BEGIN
  FOR lan IN 1..6 LOOP -- các dòng tổng lồng nhau tối đa 5 cấp
    FOR r IN SELECT ma, cong_thuc FROM vn_fs_line WHERE bao_cao = p_bc AND cong_thuc <> '' ORDER BY thu_tu DESC LOOP
      v := COALESCE((p_so ->> r.ma)::numeric, 0); -- tài khoản xếp thẳng vào dòng tổng, ví dụ 4111 vào mã 411
      FOR m IN SELECT regexp_matches(r.cong_thuc, '([+-]?)(\d+[ab]?)', 'g') LOOP
        v := v + CASE m[1] WHEN '-' THEN -1 ELSE 1 END * COALESCE((kq ->> m[2])::numeric, 0);
      END LOOP;
      kq := jsonb_set(kq, ARRAY[r.ma], to_jsonb(v));
    END LOOP;
  END LOOP;
  RETURN kq;
END $$;

-- Báo cáo B01, B02, B03. nay/truoc là hai cột số; canhbao khác rỗng khi số liệu không tự khớp
CREATE OR REPLACE FUNCTION vn_fs_baocao(p_bc text, p_client numeric, p_schema numeric, p_role numeric, p_user numeric, p_org text, p_from date, p_to date, p_hide text)
RETURNS TABLE (thu_tu int, ma text, ten text, kieu text, nay numeric, truoc numeric, canhbao text) LANGUAGE plpgsql STABLE AS $$
DECLARE o numeric[] := vn_fs_orgs(p_client, p_role, p_user, p_org); a jsonb; b jsonb; f2 date; t2 date; cb text := ''; x numeric; t text;
BEGIN
  IF p_from > p_to THEN RAISE EXCEPTION 'Từ ngày phải trước đến ngày'; END IF;
  IF p_bc = 'B01' THEN t2 := date_trunc('year', p_to)::date - 1; f2 := date_trunc('year', t2)::date;
  ELSE f2 := (p_from - interval '1 year')::date; t2 := (p_to - interval '1 year')::date;
    IF p_to = (date_trunc('month', p_to) + interval '1 month - 1 day')::date THEN t2 := (date_trunc('month', t2) + interval '1 month - 1 day')::date; END IF;
  END IF;
  EXECUTE format('SELECT COALESCE(jsonb_object_agg(ma, s), ''{}'') FROM (SELECT ma, SUM(so) s FROM vn_fs_%s_val($1,$2,$3,$4,$5) GROUP BY ma) q WHERE ma IS NOT NULL', lower(p_bc)) INTO a USING p_client, p_schema, o, p_from, p_to;
  EXECUTE format('SELECT COALESCE(jsonb_object_agg(ma, s), ''{}'') FROM (SELECT ma, SUM(so) s FROM vn_fs_%s_val($1,$2,$3,$4,$5) GROUP BY ma) q WHERE ma IS NOT NULL', lower(p_bc)) INTO b USING p_client, p_schema, o, f2, t2;
  a := vn_fs_tinh(p_bc, a); b := vn_fs_tinh(p_bc, b);
  IF p_bc = 'B01' AND round((a ->> '280')::numeric - (a ->> '440')::numeric, 2) <> 0 THEN
    cb := 'Tổng tài sản lệch tổng nguồn vốn ' || to_char((a ->> '280')::numeric - (a ->> '440')::numeric, 'FM999G999G999G999G990') || '. '; END IF;
  IF p_bc = 'B03' THEN
    SELECT COALESCE(SUM(q.no_ - q.co), 0) INTO x FROM vn_fs_fact(p_client, p_schema, o, p_to) q WHERE q.tk LIKE '11%';
    IF round(x - (a ->> '70')::numeric, 2) <> 0 THEN cb := 'Tiền cuối kỳ lệch sổ cái ' || to_char((a ->> '70')::numeric - x, 'FM999G999G999G999G990') || '. '; END IF;
  END IF;
  -- Tài khoản tạm 998 chỉ báo khi còn số dư: sai rồi đã đảo thì thôi
  SELECT string_agg(q.tk, ', ' ORDER BY q.tk) INTO t FROM (SELECT f.tk, f.loai_tk, SUM(f.no_ - f.co) AS du FROM vn_fs_fact(p_client, p_schema, o, p_to) f GROUP BY f.tk, f.loai_tk) q
    WHERE q.loai_tk <> 'M' AND q.tk NOT LIKE '911%' AND (CASE WHEN q.tk LIKE '998%' THEN round(q.du, 2) <> 0 ELSE CASE p_bc
      WHEN 'B01' THEN q.loai_tk NOT IN ('E', 'R') AND NOT EXISTS (SELECT 1 FROM vn_fs_acct m WHERE m.bao_cao = 'B01' AND q.tk LIKE m.dau_tk || '%')
      WHEN 'B02' THEN q.loai_tk IN ('E', 'R') AND NOT EXISTS (SELECT 1 FROM vn_fs_acct m WHERE m.bao_cao = 'B02' AND q.tk LIKE m.dau_tk || '%')
      ELSE NOT EXISTS (SELECT 1 FROM vn_fs_cash m WHERE q.tk LIKE m.dau_tk || '%') END END);
  IF t IS NOT NULL THEN cb := cb || 'Tài khoản chưa xếp vào chỉ tiêu hoặc là tài khoản kỹ thuật: ' || t || '. '; END IF;
  RETURN QUERY SELECT l.thu_tu, l.ma, l.ten, l.kieu, round(COALESCE((a ->> l.ma)::numeric, 0)), round(COALESCE((b ->> l.ma)::numeric, 0)), cb FROM vn_fs_line l
    WHERE l.bao_cao = p_bc AND (COALESCE(p_hide, 'N') <> 'Y' OR l.kieu IN ('T', 'H') OR (l.kieu = 'N' AND l.ma = '') OR COALESCE((a ->> l.ma)::numeric, 0) <> 0 OR COALESCE((b ->> l.ma)::numeric, 0) <> 0)
    ORDER BY l.thu_tu;
END $$;

-- Bảng cân đối số phát sinh: cấp 1 và chi tiết. Tài khoản lưỡng tính để số dư hai bên theo từng đối tượng
CREATE OR REPLACE FUNCTION vn_fs_cdps(p_client numeric, p_schema numeric, p_role numeric, p_user numeric, p_org text, p_from date, p_to date, p_cap1 text)
RETURNS TABLE (tk text, ten text, cap int, dk_no numeric, dk_co numeric, ps_no numeric, ps_co numeric, ck_no numeric, ck_co numeric) LANGUAGE sql STABLE AS $$
  WITH f AS (SELECT f.*, f.loai_tk IN ('E', 'R') AND f.ngay < date_trunc('year', p_from) AS lai_namtruoc FROM vn_fs_fact(p_client, p_schema, vn_fs_orgs(p_client, p_role, p_user, p_org), p_to) f),
  g AS ( -- lãi lỗ các năm trước chưa kết chuyển được đưa vào 4211
    SELECT CASE WHEN lai_namtruoc THEN '4211' ELSE f.tk END AS tk, CASE WHEN f.tk ~ '^(131|138|331|334|338)' THEN f.doitac ELSE 0 END AS dt,
      SUM(no_ - co) FILTER (WHERE ngay < p_from) AS dk, SUM(no_) FILTER (WHERE ngay >= p_from) AS n, SUM(co) FILTER (WHERE ngay >= p_from) AS c, SUM(no_ - co) AS ck FROM f GROUP BY 1, 2),
  d AS (SELECT g.tk, SUM(GREATEST(COALESCE(dk, 0), 0)) a, SUM(GREATEST(-COALESCE(dk, 0), 0)) b, SUM(COALESCE(n, 0)) c, SUM(COALESCE(g.c, 0)) d, SUM(GREATEST(ck, 0)) e, SUM(GREATEST(-ck, 0)) f FROM g GROUP BY g.tk),
  h AS (SELECT left(d.tk, 3) AS tk, 1 AS cap, CASE WHEN lt THEN SUM(a) ELSE GREATEST(SUM(a - b), 0) END a, CASE WHEN lt THEN SUM(b) ELSE GREATEST(SUM(b - a), 0) END b,
      SUM(c) c, SUM(d) d, CASE WHEN lt THEN SUM(e) ELSE GREATEST(SUM(e - f), 0) END e, CASE WHEN lt THEN SUM(f) ELSE GREATEST(SUM(f - e), 0) END f
      FROM d CROSS JOIN LATERAL (SELECT d.tk ~ '^(131|136|138|331|333|334|336|338)' AS lt) l GROUP BY 1, lt
    UNION ALL SELECT d.tk, 2, a, b, c, d, e, f FROM d WHERE length(d.tk) > 3 AND COALESCE(p_cap1, 'N') <> 'Y')
  SELECT h.tk, (SELECT e.name::text FROM c_elementvalue e JOIN c_acctschema_element s ON s.c_element_id = e.c_element_id AND s.elementtype = 'AC' AND s.c_acctschema_id = p_schema WHERE e.value = h.tk LIMIT 1),
    h.cap, a, b, c, d, e, f FROM h WHERE a <> 0 OR b <> 0 OR c <> 0 OR d <> 0 OR e <> 0 OR f <> 0 ORDER BY h.tk, h.cap
$$;

-- Phần đầu trang: tên, địa chỉ đơn vị báo cáo và phạm vi số liệu
CREATE OR REPLACE FUNCTION vn_fs_donvi(p_client numeric, p_role numeric, p_user numeric, p_org text) RETURNS TABLE (don_vi text, dia_chi text, pham_vi text) LANGUAGE sql STABLE AS $$
  WITH o AS (SELECT g.*, COUNT(*) OVER () AS n FROM ad_org g WHERE g.ad_client_id = p_client AND g.isactive = 'Y' AND g.ad_org_id = ANY (vn_fs_orgs(p_client, p_role, p_user, p_org)))
  SELECT CASE WHEN (SELECT COUNT(*) FROM o) = 1 THEN (SELECT name::text FROM o) ELSE (SELECT name::text FROM ad_client WHERE ad_client_id = p_client) END,
    (SELECT concat_ws(', ', l.address1, l.city) FROM o JOIN ad_orginfo i USING (ad_org_id) JOIN c_location l ON l.c_location_id = i.c_location_id ORDER BY o.ad_org_id LIMIT 1),
    CASE WHEN COALESCE(p_org, '') = '' THEN 'Phạm vi: cộng gộp ' || (SELECT COUNT(*) FROM o) || ' đơn vị được quyền xem, chưa hợp nhất'
      WHEN (SELECT COUNT(*) FROM o) = 1 THEN '' ELSE 'Phạm vi: ' || (SELECT string_agg(name, '; ' ORDER BY ad_org_id) FROM o) END
$$;
