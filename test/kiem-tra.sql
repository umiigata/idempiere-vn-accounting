-- Đối chiếu báo cáo với số tính tay (test/mong-doi.csv). Chỉ chạy trên database thử; mọi thay đổi bị hủy ở cuối (ROLLBACK).
-- test/run.sh gọi tệp này với biến tenant, đứng ở thư mục test/
\set ON_ERROR_STOP 1
\pset pager off
SET search_path = adempiere;
BEGIN;
CREATE TEMP TABLE mong(bao_cao text, ma text, trieu numeric);
\copy mong from mong-doi.csv csv header
CREATE TEMP TABLE bt(ngay date, no_ text, co text, trieu numeric, dt text);
\copy bt from but-toan.csv csv header
CREATE TEMP TABLE ts AS SELECT c.ad_client_id AS c, s.c_acctschema_id AS s, (SELECT MIN(ad_role_id) FROM ad_role r WHERE r.ad_client_id = c.ad_client_id) AS r,
  (SELECT MIN(ad_org_id) FROM ad_org o WHERE o.ad_client_id = c.ad_client_id) AS o FROM ad_client c JOIN c_acctschema s USING (ad_client_id) WHERE c.name = :'tenant';
CREATE TEMP TABLE kq(ten text, co numeric, mong numeric);
CREATE FUNCTION pg_temp.bc(b text, f date, t date) RETURNS TABLE (ma text, nay numeric, truoc numeric, canhbao text) LANGUAGE sql AS $$ SELECT q.ma, q.nay, q.truoc, q.canhbao FROM ts, vn_fs_baocao(b, ts.c, ts.s, ts.r, 0, NULL, f, t, 'N') q WHERE q.ma <> '' $$;
CREATE FUNCTION pg_temp.so(b text, m text, f date, t date) RETURNS numeric LANGUAGE sql AS $$ SELECT nay FROM pg_temp.bc(b, f, t) WHERE ma = m $$;
CREATE FUNCTION pg_temp.b09(f date, t date) RETURNS TABLE (muc text, kieu text, ten text, c1 numeric, c2 numeric, c3 numeric, c4 numeric, canhbao text) LANGUAGE sql AS $$ SELECT q.muc, q.kieu, q.ten, q.c1, q.c2, q.c3, q.c4, q.canhbao FROM ts, vn_fs_b09(ts.c, ts.s, ts.r, 0, NULL, f, t, 'Y') q $$;
CREATE FUNCTION pg_temp.lech(f date, t date) RETURNS numeric LANGUAGE sql AS $$ SELECT COUNT(*) FROM (SELECT canhbao FROM pg_temp.b09(f, t) LIMIT 1) q WHERE canhbao ~ 'lệch|chưa xếp' $$;
-- thêm một bút toán thẳng vào sổ, chỉ để thử tình huống cuối năm
CREATE FUNCTION pg_temp.j(d date, doc int, dr text, cr text, a numeric) RETURNS void LANGUAGE plpgsql AS $$
DECLARE r fact_acct; i int; BEGIN
  FOR i IN 1..2 LOOP SELECT f.* INTO STRICT r FROM fact_acct f, ts WHERE f.ad_client_id = ts.c LIMIT 1;
    r.fact_acct_id := 90000000 + (random() * 9000000)::int; r.fact_acct_uu := gen_random_uuid(); r.record_id := 99000000 + doc; r.line_id := NULL; r.dateacct := d; r.datetrx := d; r.c_bpartner_id := NULL;
    SELECT e.c_elementvalue_id INTO STRICT r.account_id FROM c_elementvalue e, ts WHERE e.ad_client_id = ts.c AND e.value = CASE i WHEN 1 THEN dr ELSE cr END;
    r.amtacctdr := CASE i WHEN 1 THEN a ELSE 0 END; r.amtacctcr := CASE i WHEN 2 THEN a ELSE 0 END;
    INSERT INTO fact_acct SELECT r.*; END LOOP; END $$;

-- 1. Hệ thống tài khoản
CREATE TEMP TABLE tk AS SELECT e.c_elementvalue_id, e.value, e.accounttype, e.issummary, e.description, p.value AS cha FROM ts JOIN c_acctschema_element s ON s.c_acctschema_id = ts.s AND s.elementtype = 'AC' JOIN c_element l ON l.c_element_id = s.c_element_id
  JOIN c_elementvalue e ON e.c_element_id = l.c_element_id LEFT JOIN ad_treenode n ON n.ad_tree_id = l.ad_tree_id AND n.node_id = e.c_elementvalue_id LEFT JOIN c_elementvalue p ON p.c_elementvalue_id = n.parent_id AND n.parent_id > 0;
INSERT INTO kq SELECT 'TK: số tài khoản cấp 1 theo Phụ lục II', COUNT(*), 71 FROM tk WHERE length(value) = 3 AND value NOT IN ('998', '999')
  UNION ALL SELECT 'TK: cấp dưới nằm sai chỗ trên cây', COUNT(*), 0 FROM tk WHERE (length(value) = 3) <> (cha IS NULL) OR value NOT LIKE COALESCE(cha, '') || '%'
  UNION ALL SELECT 'TK: cha không phải tài khoản tổng hợp', COUNT(*), 0 FROM tk a WHERE (a.issummary = 'Y') <> EXISTS (SELECT 1 FROM tk b WHERE b.cha = a.value)
  UNION ALL SELECT 'TK: mặc định rơi vào 9981', COUNT(*), 0 FROM ts JOIN c_acctschema_default d ON d.c_acctschema_id = ts.s CROSS JOIN LATERAL jsonb_each_text(to_jsonb(d)) x JOIN c_validcombination v ON x.key LIKE '%\_acct' AND v.c_validcombination_id::text = x.value JOIN tk ON tk.c_elementvalue_id = v.account_id WHERE tk.value = '9981'
  UNION ALL SELECT 'TK: tài khoản chi tiết chưa xếp vào ' || b.bc || ': ' || COALESCE(string_agg(tk.value, ' '), ''), COUNT(tk.value), 0 FROM (VALUES ('B01', 'ALO'), ('B02', 'ER'), ('B03', 'ALOER')) b(bc, loai) LEFT JOIN tk ON tk.issummary = 'N' AND tk.value !~ '^(998|911)' AND strpos(b.loai, tk.accounttype) > 0
       AND NOT EXISTS (SELECT 1 FROM vn_fs_acct a WHERE a.bao_cao = b.bc AND tk.value LIKE a.dau_tk || '%') AND NOT EXISTS (SELECT 1 FROM vn_fs_cash a WHERE b.bc = 'B03' AND tk.value LIKE a.dau_tk || '%') GROUP BY b.bc;

-- 2. Từng chỉ tiêu so với số tính tay; chỉ tiêu không nêu thì phải bằng 0
INSERT INTO kq SELECT 'Sổ: số dòng', COUNT(*), (SELECT 2 * COUNT(*) FROM bt) FROM fact_acct f, ts WHERE f.ad_client_id = ts.c UNION ALL SELECT 'Sổ: Nợ - Có', SUM(amtacctdr - amtacctcr), 0 FROM fact_acct f, ts WHERE f.ad_client_id = ts.c;
INSERT INTO kq SELECT b || ' ' || q.ma, q.nay, COALESCE(m.trieu, 0) * 1000000 FROM unnest(ARRAY['B01', 'B02', 'B03']) b CROSS JOIN LATERAL pg_temp.bc(b, '2026-01-01', '2026-12-31') q LEFT JOIN mong m ON m.bao_cao = b AND m.ma = q.ma;
INSERT INTO kq SELECT 'Chỉ tiêu tính tay không có trên báo cáo', COUNT(*), 0 FROM mong m WHERE NOT EXISTS (SELECT 1 FROM vn_fs_line l WHERE l.bao_cao = m.bao_cao AND l.ma = m.ma);
INSERT INTO kq SELECT 'B01 đầu năm ' || x.ma, (SELECT truoc FROM pg_temp.bc('B01', '2026-01-01', '2026-12-31') q WHERE q.ma = x.ma), x.m * 1000000::numeric FROM (VALUES ('111', 17000), ('141', 1000), ('222', 3000), ('311', 1000), ('411', 20000), ('280', 21000), ('440', 21000)) x(ma, m);
INSERT INTO kq SELECT 'Cảnh báo ' || b, COUNT(*), 0 FROM unnest(ARRAY['B01', 'B02', 'B03']) b LEFT JOIN LATERAL pg_temp.bc(b, '2026-01-01', '2026-12-31') q ON q.canhbao <> '' WHERE q.ma IS NOT NULL GROUP BY b;
INSERT INTO kq SELECT 'Mọi tháng: tài sản lệch nguồn vốn', SUM(abs(pg_temp.so('B01', '280', d::date, e) - pg_temp.so('B01', '440', d::date, e))), 0 FROM (SELECT d, (d + interval '1 month - 1 day')::date AS e FROM generate_series(timestamp '2026-01-01', '2026-12-01', '1 month') d) q
  UNION ALL SELECT '9 tháng + quý 4 = cả năm, ' || b || ' ' || m, pg_temp.so(b, m, '2026-01-01', '2026-09-30') + pg_temp.so(b, m, '2026-10-01', '2026-12-31'), pg_temp.so(b, m, '2026-01-01', '2026-12-31') FROM (VALUES ('B02', '60'), ('B03', '20'), ('B03', '30'), ('B03', '40')) x(b, m);

-- 3. Thuyết minh khớp báo cáo
INSERT INTO kq SELECT 'B09: lệch báo cáo, cả năm', pg_temp.lech('2026-01-01', '2026-12-31'), 0 UNION ALL SELECT 'B09: lệch báo cáo, quý 3', pg_temp.lech('2026-07-01', '2026-09-30'), 0
  UNION ALL SELECT 'B09: mã ' || q.bao_cao || ' chưa có mục: ' || COALESCE(string_agg(ma, ' '), ''), COUNT(ma), 0 FROM (SELECT DISTINCT a.bao_cao, x.ma FROM vn_fs_acct a CROSS JOIN LATERAL (VALUES (a.ma_no), (a.ma_co)) x(ma) WHERE a.bao_cao IN ('B01', 'B02') AND vn_fs_tm_dan(a.bao_cao, x.ma) IS NULL) q GROUP BY q.bao_cao;
CREATE TEMP TABLE n AS SELECT * FROM pg_temp.b09('2026-01-01', '2026-12-31');
INSERT INTO kq SELECT 'B09 ' || x.muc || ' ' || x.ten || ' cột ' || x.cot, (SELECT (ARRAY[c1, c2, c3, c4])[x.cot] FROM n WHERE n.muc = x.muc AND n.ten = x.ten), x.m * 1000000::numeric FROM (VALUES
  ('V.9', 'Nguyên giá TSCĐ thuê tài chính', 2, 900), ('V.9', 'Giá trị hao mòn lũy kế', 4, -500), ('V.9', 'Giá trị còn lại', 4, 4090), ('V.12', 'Giá trị còn lại', 4, 145), ('V.13', 'Giá trị còn lại', 4, 1160), ('V.16', 'Cộng', 4, 3700),
  ('V.7', 'Chi phí sản xuất, kinh doanh dở dang', 1, 150), ('V.15', 'Cộng', 1, 15), ('V.32e', 'Cộng', 1, 250), ('V.32h', 'Cộng', 4, 47), ('V.32k', 'Cộng', 1, 30), ('VII.5', 'Lãi tiền gửi, tiền cho vay', 1, 50),
  ('VII.10', 'Chi phí khấu hao TSCĐ', 1, 450), ('VII.10', 'Chi phí nhân công', 1, 900), ('VII.11', 'Chi phí thuế TNDN hoãn lại', 1, 20)) x(muc, ten, cot, m);
INSERT INTO kq SELECT 'B09: số mục còn thiếu lời được đếm đúng', (SELECT substring(canhbao FROM 'Còn (\d+) mục')::numeric FROM n LIMIT 1), (SELECT COUNT(*) FROM n WHERE kieu = 'X');

-- 4. Sang năm sau, trước và sau khi kết chuyển qua 911
CREATE TEMP TABLE goc AS SELECT b, q.ma, q.nay FROM unnest(ARRAY['B01', 'B02', 'B03']) b CROSS JOIN LATERAL pg_temp.bc(b, '2026-01-01', '2026-12-31') q;
INSERT INTO kq SELECT '2027 chưa kết chuyển: 420a', pg_temp.so('B01', '420a', '2027-01-01', '2027-03-31'), 1511000000 UNION ALL SELECT '2027: 420b', pg_temp.so('B01', '420b', '2027-01-01', '2027-03-31'), 0 UNION ALL SELECT '2027: B09 lệch', pg_temp.lech('2027-01-01', '2027-03-31'), 0;
DO $$ DECLARE r record; l numeric := 0; BEGIN
  FOR r IN SELECT e.value, SUM(f.amtacctdr - f.amtacctcr) AS b FROM fact_acct f JOIN c_elementvalue e ON e.c_elementvalue_id = f.account_id JOIN ts ON ts.c = f.ad_client_id WHERE e.accounttype IN ('E', 'R') GROUP BY 1 LOOP l := l + r.b;
    IF r.b > 0 THEN PERFORM pg_temp.j('2026-12-31', 1, '911', r.value, r.b); ELSIF r.b < 0 THEN PERFORM pg_temp.j('2026-12-31', 1, r.value, '911', -r.b); END IF; END LOOP;
  PERFORM pg_temp.j('2026-12-31', 1, '911', '4212', -l); END $$;
INSERT INTO kq SELECT 'Sau kết chuyển: số chỉ tiêu đổi', COUNT(*), 0 FROM goc JOIN LATERAL pg_temp.bc(goc.b, '2026-01-01', '2026-12-31') q ON q.ma = goc.ma WHERE q.nay <> goc.nay
  UNION ALL SELECT 'Sau kết chuyển: B09 lệch', pg_temp.lech('2026-01-01', '2026-12-31'), 0 UNION ALL SELECT 'Sau kết chuyển: 2027 420a', pg_temp.so('B01', '420a', '2027-01-01', '2027-03-31'), 1511000000;

-- 5. Tài khoản kỹ thuật 998: đã về 0 thì không cảnh báo, còn số dư thì phải cảnh báo
DO $$ BEGIN PERFORM pg_temp.j('2026-12-30', 2, '9982', '112', 5000000); PERFORM pg_temp.j('2026-12-31', 3, '112', '9982', 5000000); END $$;
INSERT INTO kq SELECT '9982 đã về 0: cảnh báo ' || b, COUNT(q.ma), 0 FROM unnest(ARRAY['B01', 'B02', 'B03']) b LEFT JOIN LATERAL pg_temp.bc(b, '2026-01-01', '2026-12-31') q ON q.canhbao <> '' GROUP BY b;
INSERT INTO kq SELECT '9982 còn số dư: phải cảnh báo ' || b, COUNT(*), 1 FROM unnest(ARRAY['B01', 'B02', 'B03']) b CROSS JOIN LATERAL (SELECT canhbao FROM pg_temp.bc(b, '2026-01-01', '2026-12-30') LIMIT 1) q WHERE canhbao LIKE '%9982%' GROUP BY b;

-- 6. Làm sai cố ý thì phải cảnh báo
DELETE FROM vn_fs_acct WHERE bao_cao = 'B01' AND dau_tk = '242';
INSERT INTO kq SELECT 'Bỏ xếp tài khoản 242: B01 phải cảnh báo', COUNT(*), 1 FROM (SELECT canhbao FROM pg_temp.bc('B01', '2026-01-01', '2026-12-31') LIMIT 1) q WHERE canhbao LIKE '%242%' AND canhbao LIKE '%lệch%';

SELECT CASE WHEN round(co) IS NOT DISTINCT FROM round(mong) THEN 'ĐẠT' ELSE 'SAI' END AS kq, COUNT(*) FROM kq GROUP BY 1;
SELECT * FROM kq WHERE round(co) IS DISTINCT FROM round(mong) ORDER BY ten;
SELECT COUNT(*) FILTER (WHERE round(co) IS DISTINCT FROM round(mong)) = 0 AND COUNT(*) > 100 AS dat FROM kq \gset
ROLLBACK;
\if :dat
\echo KET QUA: DAT
\else
DO $$ BEGIN RAISE EXCEPTION 'Có phép kiểm tra không đạt'; END $$;
\endif
