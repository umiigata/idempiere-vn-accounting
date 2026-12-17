#!/bin/bash
# Cài hệ thống tài khoản và báo cáo tài chính theo Thông tư 99/2025/TT-BTC vào iDempiere. Đọc README.md và SAO LƯU DATABASE trước.
#
#   ./run.sh tai-khoan <database> "<tenant>"                                  bổ sung tài khoản còn thiếu và cây tài khoản
#   ./run.sh cai       <database> "<tenant>"                                  cài hoặc cập nhật 5 báo cáo
#   ./run.sh thue      <database> "<tenant>" [khoan-nop]                      thêm mẫu in Bảng kê thuế GTGT; khoan-nop: thêm ba khoản nộp thuế
#   ./run.sh xuat      <database> "<tenant>" <user> <thư mục> <từ> <đến> [đơn vị]   xuất PDF và Excel, ngày dạng 2026-12-31
#
# Biến môi trường: IDEMPIERE_HOME (bắt buộc), PGPASSWORD hoặc ~/.pgpass, JAVA_HOME; PGHOST, PGPORT, PGUSER nếu khác mặc định.
set -euo pipefail
huong_dan() { sed -n '2,9s/^# \{0,1\}//p' "$0"; exit 1; }
loi() { echo "LỖI: $*" >&2; exit 1; }
[ $# -ge 3 ] || huong_dan
HERE="$(cd "$(dirname "$0")" && pwd)"
VIEC="$1" DB="$2" TENANT="$3"; shift 3
[ -n "${IDEMPIERE_HOME:-}" ] || loi "chưa đặt IDEMPIERE_HOME (thư mục có idempiere.properties và plugins/)"
S="$(cd "$IDEMPIERE_HOME" && pwd)"
[ -f "$S/idempiere.properties" ] && [ -d "$S/plugins" ] || loi "$S không phải thư mục cài iDempiere"
[[ "$DB" =~ ^[A-Za-z0-9_]+$ ]] || loi "tên database không hợp lệ: $DB"
export PGHOST="${PGHOST:-localhost}" PGPORT="${PGPORT:-5432}" PGUSER="${PGUSER:-adempiere}"
J="${JAVA_HOME:+$JAVA_HOME/bin/}"
command -v "${J}javac" >/dev/null || loi "cần JDK 17 trở lên (đặt JAVA_HOME)"

SRC=("$HERE"/installer/src/vnacct/*.java)
OPT=(-Dvn.taikhoan="$HERE/coa/tt99.csv" -Dvn.jrxml="$HERE/reports/jrxml")
case "$VIEC" in
  tai-khoan) LOP=vnacct.TaiKhoan ;;
  cai) LOP=vnacct.BaoCao
    command -v psql >/dev/null || loi "không thấy psql trong PATH"
    [ "$(psql -d "$DB" -XAtq -v t="$TENANT" <<<"SELECT COUNT(*) FROM adempiere.ad_client WHERE name = :'t'")" = 1 ] || loi "không thấy tenant \"$TENANT\" trong database $DB"
    cd "$HERE/reports"
    # Một giao dịch duy nhất: lỗi giữa chừng thì không đổi gì
    psql -d "$DB" -Xq1 -v ON_ERROR_STOP=1 -c "SET search_path=adempiere" -c "SET client_min_messages=warning" -f sql/ham.sql \
      -c "\\copy vn_fs_line from mau/chi-tieu.csv csv header force not null ma,cong_thuc" -c "\\copy vn_fs_acct from mau/tai-khoan.csv csv header force not null tach" \
      -c "\\copy vn_fs_cash from mau/luu-chuyen.csv csv header force not null ma_thu,ma_chi" -f sql/b09.sql \
      -c "\\copy vn_fs_tm_muc from mau/thuyet-minh-muc.csv csv header force not null ma" -c "\\copy vn_fs_tm_dong from mau/thuyet-minh-dong.csv csv header" \
      -c "\\copy vn_fs_tm_loi from mau/thuyet-minh-loi.csv csv header" ;;
  thue) LOP=vnacct.Thue; [ -z "${1:-}" ] || [ "$1" = khoan-nop ] || huong_dan
    OPT+=(-Dvn.them="${1:-}") ;;
  xuat) LOP=vnacct.BaoCao; [ $# -ge 4 ] || huong_dan
    mkdir -p "$2"; OPT+=(-Dvn.user="$1" -Dvn.ra="$(cd "$2" && pwd)" -Dvn.tu="$3" -Dvn.den="$4"); [ -z "${5:-}" ] || OPT+=(-Dvn.org="$5") ;;
  tenant-thu|but-toan|hoa-don|in-bang-ke) LOP=vnacct.TenantThu # chỉ test/run.sh gọi
    [[ "$DB" == *_test ]] || loi "$VIEC chỉ chạy trên database có tên kết thúc bằng _test"
    SRC+=("$HERE"/test/src/vnacct/*.java); OPT+=(-Dvn.buttoan="$HERE/test/but-toan.csv" -Dvn.ra="${1:-}") ;;
  *) huong_dan ;;
esac

# Chạy một bản iDempiere tạm, không mở cổng web, trỏ vào database đã chọn; không đụng server đang chạy
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
C="$W/conf/org.eclipse.equinox.simpleconfigurator"; mkdir -p "$W/classes" "$C"
"${J}javac" --release 17 -nowarn -encoding UTF-8 -d "$W/classes" -cp "$(printf '%s:' "$S"/plugins/*.jar)" "${SRC[@]}"
"${J}jar" cfm "$W/vnacct.jar" "$HERE/installer/META-INF/MANIFEST.MF" -C "$W/classes" . -C "$HERE/installer" plugin.xml
sed "s#,plugins/#,file:$S/plugins/#" "$S/configuration/org.eclipse.equinox.simpleconfigurator/bundles.info" > "$C/bundles.info"
echo "vnacct.installer,1.0.0,file:$W/vnacct.jar,4,false" >> "$C/bundles.info"
OSGI=("$S"/plugins/org.eclipse.osgi_*.jar); LAUNCHER=("$S"/plugins/org.eclipse.equinox.launcher_1.*.jar)
sed -e "s#reference\\\\:file\\\\:#reference\\\\:file\\\\:$S/plugins/#g" -e "s#^osgi.framework=.*#osgi.framework=file\\\\:${OSGI[0]}#" \
  -e "/^eclipse.application=/d;/^osgi.instance.area/d;/^eclipse.p2/d" -e "s/^osgi.noShutdown=.*/osgi.noShutdown=false/" "$S/configuration/config.ini" > "$W/conf/config.ini"
echo "osgi.configuration.cascaded=false" >> "$W/conf/config.ini"
sed "s/DBname\\\\=[A-Za-z0-9_]*/DBname\\\\=$DB/" "$S/idempiere.properties" > "$W/idempiere.properties"
cd "$S"
"${J}java" -Dosgi.compatibility.bootdelegation=true -Djava.awt.headless=true -DIDEMPIERE_HOME="$S" -DPropertyFile="$W/idempiere.properties" \
  -Dvn.viec="$VIEC" -Dvn.lop="$LOP" -Dvn.db="$DB" -Dvn.tenant="$TENANT" "${OPT[@]}" -jar "${LAUNCHER[0]}" \
  -configuration "$W/conf" -data "$W/ws" -application vnacct.installer.app -consoleLog > "$W/log" 2>&1 || true
if grep -q '^\[VN\] HOAN TAT' "$W/log"; then grep '^\[VN\]' "$W/log"
else tail -60 "$W/log" >&2; loi "chưa hoàn tất, xem thông báo ở trên"; fi
