#!/bin/bash
# Kiểm tra trọn vẹn trên một database thử: tạo tenant, nạp tài khoản, ghi sổ bút toán mẫu, cài báo cáo, đối chiếu số, xuất PDF/Excel.
#   test/run.sh <database kết thúc bằng _test>
# Database phải là bản iDempiere 14 sạch, ví dụ: createdb vnacct_test && pg_restore --no-owner -d vnacct_test <bản sao lưu>
set -euo pipefail
cd "$(dirname "$0")/.."
DB="${1:?Cách dùng: test/run.sh <database>_test}"; T="Công ty Mẫu"
[[ "$DB" == *_test ]] || { echo "Tên database phải kết thúc bằng _test"; exit 1; }
export PGHOST="${PGHOST:-localhost}" PGUSER="${PGUSER:-adempiere}"
kiem_tra() { (cd test && psql -d "$DB" -Xq -v tenant="$T" -f kiem-tra.sql); }
sql() { psql -d "$DB" -XAtq -c "SET search_path=adempiere" -c "$1"; }
./run.sh tenant-thu "$DB" "$T"
./run.sh tai-khoan "$DB" "$T"
./run.sh but-toan "$DB" "$T"
./run.sh cai "$DB" "$T"
kiem_tra
echo "== Cài lại: giữ lời người dùng đã sửa, không sinh trùng"
dem="SELECT (SELECT COUNT(*) FROM ad_process WHERE value LIKE 'VN\\_%') || '/' || (SELECT COUNT(*) FROM ad_menu) || '/' || (SELECT COUNT(*) FROM ad_column) || '/' || (SELECT COUNT(*) FROM vn_fs_note)"
sql "UPDATE vn_fs_note SET textmsg='Lời người dùng sửa' WHERE value='I.2'"
truoc="$(sql "$dem")"; ./run.sh cai "$DB" "$T"; ./run.sh tai-khoan "$DB" "$T"; [ "$truoc" = "$(sql "$dem")" ]
[ "$(sql "SELECT textmsg FROM vn_fs_note WHERE value='I.2'")" = "Lời người dùng sửa" ]
sql "UPDATE vn_fs_note SET textmsg=(SELECT noi_dung FROM vn_fs_tm_loi WHERE muc='I.2') WHERE value='I.2'" # trả lại lời mẫu cho bản xem thử
echo "== Cài cho tenant thứ hai: tenant thứ nhất không mất quyền"
quyen="SELECT string_agg(r.ad_client_id || ':' || n, ' ' ORDER BY r.ad_client_id) FROM (SELECT r.ad_client_id, COUNT(*) n FROM ad_process_access a JOIN ad_process p USING (ad_process_id) JOIN ad_role r USING (ad_role_id) WHERE p.value LIKE 'VN\\_%' GROUP BY 1) r"
echo "trước: $(sql "$quyen")"; ./run.sh cai "$DB" GardenWorld; echo "sau: $(sql "$quyen")"
[[ " $(sql "$quyen") " == *" 11:"* && "$(sql "$quyen")" == *"$(sql "SELECT ad_client_id FROM ad_client WHERE name='$T'"):"* ]]
kiem_tra
./run.sh xuat "$DB" "$T" MauAdmin docs/sample 2026-01-01 2026-12-31
echo "== Bảng kê thuế GTGT và khoản nộp thuế"
./run.sh thue "$DB" "$T"
[ "$(sql "SELECT COUNT(*) FROM c_charge WHERE name LIKE 'Nộp thuế %'")" = 0 ] # không ghi khoan-nop thì không thêm khoản mục
./run.sh thue "$DB" "$T" khoan-nop
thue="SELECT (SELECT COUNT(*) FROM ad_printformat) || '/' || (SELECT COUNT(*) FROM ad_printformatitem) || '/' || (SELECT COUNT(*) FROM c_charge)"
truoc="$(sql "$thue")"; ./run.sh thue "$DB" "$T" khoan-nop; [ "$truoc" = "$(sql "$thue")" ] # chạy lại không sinh trùng
tk="$(sql "SELECT string_agg(e.value, ' ' ORDER BY e.value) FROM c_charge c JOIN c_charge_acct a USING (c_charge_id) JOIN c_validcombination v ON v.c_validcombination_id=a.ch_expense_acct JOIN c_elementvalue e ON e.c_elementvalue_id=v.account_id WHERE c.name LIKE 'Nộp thuế %'")"
[ "$tk" = "33311 3334 3335" ] || { echo "SAI tài khoản nộp thuế: $tk"; exit 1; }
# Tenant không có tài khoản Việt Nam: phải báo lỗi và không thêm gì
if ./run.sh thue "$DB" GardenWorld khoan-nop >/dev/null 2>&1; then echo "SAI: GardenWorld phải báo lỗi"; exit 1; fi
[ "$truoc" = "$(sql "$thue")" ]
./run.sh hoa-don "$DB" "$T"
RA="$(mktemp -d)"; ./run.sh in-bang-ke "$DB" "$T" "$RA"
diff <(sed $'1s/^\xef\xbb\xbf//; s/\r$//' "$RA/BANG_KE_THUE_GTGT.csv") test/mong-doi-bang-ke.csv
cp "$RA/BANG_KE_THUE_GTGT.pdf" docs/sample/; rm -rf "$RA"
echo "TẤT CẢ ĐẠT"
