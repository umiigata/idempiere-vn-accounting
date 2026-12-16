#!/usr/bin/env python3
"""Sinh 5 mẫu in Jasper vào reports/jrxml/. Sửa bố cục ở đây rồi chạy lại, không sửa tay file jrxml."""
import os
from xml.sax.saxutils import escape as X
HERE = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'reports')
NAM = '(new java.text.SimpleDateFormat("ddMM").format($P{DateAcct1}).equals("0101") && new java.text.SimpleDateFormat("ddMM").format($P{DateAcct2}).equals("3112"))'
def D(p): return f'new java.text.SimpleDateFormat("dd/MM/yyyy").format($P{{{p}}})'

def A(**k): return ''.join(f' {n}="{X(str(v))}"' for n, v in k.items() if v is not None and v is not False)
def o(x, y, w, h, expr, size=8, b=False, i=False, al='Left', va='Middle', box=False, pat=None, stretch=False, style=None, pad=0, when=None, color=None, null=False):
    """Một ô chữ/số; expr là biểu thức Java."""
    return ('<textField' + A(isStretchWithOverflow=stretch and 'true', pattern=pat, isBlankWhenNull=null and 'true') + '><reportElement'
        + A(style=style, stretchType=(stretch or box) and 'ElementGroupHeight', x=x, y=y, width=w, height=h, forecolor=color) + '>'
        + (f'<printWhenExpression><![CDATA[{when}]]></printWhenExpression>' if when else '') + '</reportElement>'
        + f'<box leftPadding="{pad}" rightPadding="3">' + ('<pen lineWidth="0.5" lineColor="#808080"/>' if box else '') + '</box>'
        + f'<textElement textAlignment="{al}" verticalAlignment="{va}"><font' + A(size=size, isBold=b and 'true', isItalic=i and 'true') + '/></textElement>'
        + f'<textFieldExpression><![CDATA[{expr}]]></textFieldExpression></textField>\n')
def t(s): return '"' + s + '"'

def bao_cao(ten, W, land, cot, fields, query, tieude, ky, mau, hang, tong='', cao=15, phu='', params='', nhom=''):
    PW, PH = (842, 595) if land else (595, 842)
    dau = o(0, 0, W * 55 // 100, 14, '"Đơn vị báo cáo: " + $F{don_vi}', b=True) + o(0, 14, W * 55 // 100, 14, '"Địa chỉ: " + ($F{dia_chi} == null ? "" : $F{dia_chi})')
    r = W * 55 // 100
    dau += o(r, 0, W - r, 14, mau, b=True, al='Center') + o(r, 14, W - r, 24, t('(Kèm theo Thông tư số 99/2025/TT-BTC ngày 27 tháng 10 năm 2025 của Bộ trưởng Bộ Tài chính)'), size=7, i=True, al='Center', va='Top')
    dau += o(0, 46, W, 20, tieude, size=13, b=True, al='Center')
    y = 66
    if phu: dau += o(0, y, W, 13, phu, i=True, al='Center'); y += 13
    dau += o(0, y, W, 14, ky, size=9, i=True, al='Center'); y += 14
    dau += o(0, y, W, 12, '$F{pham_vi}', size=7, i=True, al='Center'); y += 12
    dau += o(0, y, W, 12, '"CẢNH BÁO: " + $F{canhbao}', size=8, b=True, color='#C00000', when='$F{canhbao} != null && !$F{canhbao}.isEmpty()', stretch=True); y += 12
    dau += o(0, y, W, 13, t('Đơn vị tính: VND'), i=True, al='Right'); y += 13
    head, hh = cot
    w3 = W // 3
    ky_ten = o(W - 220, 10, 220, 13, t('Phê duyệt, ngày ..... tháng ..... năm .........'), i=True, al='Center')
    for k, (a, b) in enumerate([('NGƯỜI LẬP', '(Ký, họ tên)'), ('KẾ TOÁN TRƯỞNG', '(Ký, họ tên)'), ('NGƯỜI ĐẠI DIỆN THEO PHÁP LUẬT', '(Ký, họ tên, đóng dấu)')]):
        ky_ten += o(k * w3, 28, w3, 13, t(a), b=True, al='Center') + o(k * w3, 41, w3, 12, t(b), i=True, size=7, al='Center')
    f = ''.join(f'<field name="{n}" class="{c}"/>\n' for n, c in fields + [('don_vi', 'java.lang.String'), ('dia_chi', 'java.lang.String'), ('pham_vi', 'java.lang.String')])
    if ('canhbao', 'java.lang.String') not in fields: f += '<field name="canhbao" class="java.lang.String"/>\n'
    styles = '''<style name="Goc" isDefault="true" fontName="DejaVu Sans" fontSize="8"/>
<style name="Dong" style="Goc">
<conditionalStyle><conditionExpression><![CDATA["T".equals($F{kieu}) || "N".equals($F{kieu})]]></conditionExpression><style isBold="true"/></conditionalStyle>
</style>''' if any(n == 'kieu' for n, _ in fields) else '''<style name="Goc" isDefault="true" fontName="DejaVu Sans" fontSize="8"/>
<style name="Dong" style="Goc">
<conditionalStyle><conditionExpression><![CDATA[$F{cap} == 1]]></conditionExpression><style isBold="true"/></conditionalStyle>
</style>'''
    s = f'''<?xml version="1.0" encoding="UTF-8"?>
<!-- Sinh bởi tools/tao-mau-in.py -->
<jasperReport xmlns="http://jasperreports.sourceforge.net/jasperreports" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:schemaLocation="http://jasperreports.sourceforge.net/jasperreports http://jasperreports.sourceforge.net/xsd/jasperreport.xsd" name="{ten}" pageWidth="{PW}" pageHeight="{PH}"{' orientation="Landscape"' if land else ''} columnWidth="{W}" leftMargin="{(PW - W) // 2}" rightMargin="{(PW - W) // 2}" topMargin="28" bottomMargin="24" whenNoDataType="AllSectionsNoDetail">
<property name="net.sf.jasperreports.export.xls.detect.cell.type" value="true"/>
<property name="net.sf.jasperreports.export.xls.white.page.background" value="false"/>
<property name="net.sf.jasperreports.export.xls.remove.empty.space.between.rows" value="true"/>
<property name="net.sf.jasperreports.export.xls.exclude.origin.keep.first.band.1" value="columnHeader"/>
<property name="net.sf.jasperreports.export.xls.exclude.origin.band.2" value="pageFooter"/>
<property name="net.sf.jasperreports.export.xls.wrap.text" value="true"/>
{styles}
<parameter name="AD_CLIENT_ID" class="java.lang.Integer"/>
<parameter name="AD_ROLE_ID" class="java.lang.Integer"/>
<parameter name="AD_USER_ID" class="java.lang.Integer"/>
<parameter name="C_AcctSchema_ID" class="java.lang.Integer"/>
<parameter name="AD_Org_ID" class="java.lang.String"/>
<parameter name="DateAcct1" class="java.util.Date"/>
<parameter name="DateAcct2" class="java.util.Date"/>
{params}<queryString><![CDATA[{query}]]></queryString>
{f}{tong[0] if tong else ''}{nhom}<title><band height="{y + 2}">
{dau}</band></title>
<columnHeader><band height="{hh}">
{head}</band></columnHeader>
<detail>{hang if hang.startswith('<band') else f'<band height="{cao}" splitType="Prevent">' + chr(10) + hang + '</band>'}</detail>
<pageFooter><band height="14">
{o(0, 2, W // 2, 12, '$F{don_vi}', size=7)}{o(W // 2, 2, W - W // 2, 12, '"Trang " + $V{PAGE_NUMBER}', size=7, al='Right')}</band></pageFooter>
<summary><band height="{115 + (16 if tong else 0)}">
{tong[1] if tong else ''}{ky_ten.replace('y="10"', f'y="{10 + (16 if tong else 0)}"').replace('y="28"', f'y="{28 + (16 if tong else 0)}"').replace('y="41"', f'y="{41 + (16 if tong else 0)}"')}</band></summary>
</jasperReport>
'''
    os.makedirs(HERE + '/jrxml', exist_ok=True)
    open(f'{HERE}/jrxml/{ten}.jrxml', 'w', encoding='utf8').write(s)

S, N, I = 'java.lang.String', 'java.math.BigDecimal', 'java.lang.Integer'
SO = '#,##0;(#,##0)'
for bc, ten, tieu, phu in [('B01', 'VN_B01_DN', 'BÁO CÁO TÌNH HÌNH TÀI CHÍNH', t('(Áp dụng cho doanh nghiệp đáp ứng giả định hoạt động liên tục)')),
                           ('B02', 'VN_B02_DN', 'BÁO CÁO KẾT QUẢ HOẠT ĐỘNG KINH DOANH', ''), ('B03', 'VN_B03_DN', 'BÁO CÁO LƯU CHUYỂN TIỀN TỆ', t('(Theo phương pháp gián tiếp)'))]:
    tl = {'B01': ('"TÀI SẢN / NGUỒN VỐN"', f'{NAM} ? "Số cuối năm" : "Số cuối kỳ"', '"Số đầu năm"')}.get(bc, ('"CHỈ TIÊU"', f'{NAM} ? "Năm nay" : "Kỳ này"', f'{NAM} ? "Năm trước" : "Cùng kỳ năm trước"'))
    cw = [250, 35, 50, 100, 100]; xs = [sum(cw[:k]) for k in range(5)]
    h = ''.join(o(xs[k], 0, cw[k], 24, e, b=True, al='Center', box=True) for k, e in enumerate([tl[0], '"Mã số"', '"Thuyết minh"', tl[1], tl[2]]))
    h += ''.join(o(xs[k], 24, cw[k], 12, f'"{k + 1}"', size=7, i=True, al='Center', box=True) for k in range(5))
    so = lambda c: f'("T".equals($F{{kieu}}) && !$F{{ma}}.isEmpty()) || $F{{{c}}}.signum() != 0 ? $F{{{c}}} : null'
    row = o(0, 0, cw[0], 15, '("C".equals($F{kieu}) ? "    " : "") + $F{ten}', box=True, stretch=True, style='Dong', pad=3)
    row += o(xs[1], 0, cw[1], 15, '$F{ma}', al='Center', box=True, style='Dong') + o(xs[2], 0, cw[2], 15, '$F{nay}.signum() != 0 || $F{truoc}.signum() != 0 ? $F{tm} : null', al='Center', box=True, style='Dong', null=True)
    row += o(xs[3], 0, cw[3], 15, so('nay'), al='Right', box=True, pat=SO, style='Dong', null=True) + o(xs[4], 0, cw[4], 15, so('truoc'), al='Right', box=True, pat=SO, style='Dong', null=True)
    q = f'''SELECT b.*, vn_fs_tm_dan('{bc}', b.ma) AS tm, d.* FROM vn_fs_baocao('{bc}', CAST($P{{AD_CLIENT_ID}} AS numeric), CAST($P{{C_AcctSchema_ID}} AS numeric), CAST($P{{AD_ROLE_ID}} AS numeric), CAST($P{{AD_USER_ID}} AS numeric), $P{{AD_Org_ID}}, CAST($P{{DateAcct1}} AS date), CAST($P{{DateAcct2}} AS date), $P{{VN_HideZero}}) b
CROSS JOIN vn_fs_donvi(CAST($P{{AD_CLIENT_ID}} AS numeric), CAST($P{{AD_ROLE_ID}} AS numeric), CAST($P{{AD_USER_ID}} AS numeric), $P{{AD_Org_ID}}) d ORDER BY b.thu_tu'''
    ky = f'"Tại ngày " + {D("DateAcct2")}' if bc == 'B01' else f'"Kỳ kế toán từ ngày " + {D("DateAcct1")} + " đến ngày " + {D("DateAcct2")}'
    bao_cao(ten, 535, False, (h, 36), [('thu_tu', I), ('ma', S), ('ten', S), ('kieu', S), ('nay', N), ('truoc', N), ('tm', S), ('canhbao', S)], q, t(tieu), ky,
            f'{NAM} ? "Mẫu số {bc} - DN" : "Mẫu số {bc}a - DN"', row, phu=phu, params='<parameter name="VN_HideZero" class="java.lang.String"/>\n')

cw = [50, 192] + [90] * 6; xs = [sum(cw[:k]) for k in range(8)]
h = o(0, 0, 50, 32, '"Số hiệu TK"', b=True, al='Center', box=True) + o(50, 0, 192, 32, '"Tên tài khoản kế toán"', b=True, al='Center', box=True)
for k, e in enumerate(['Số dư đầu kỳ', 'Số phát sinh trong kỳ', 'Số dư cuối kỳ']):
    h += o(242 + k * 180, 0, 180, 16, t(e), b=True, al='Center', box=True) + o(242 + k * 180, 16, 90, 16, '"Nợ"', b=True, al='Center', box=True) + o(332 + k * 180, 16, 90, 16, '"Có"', b=True, al='Center', box=True)
C = ['dk_no', 'dk_co', 'ps_no', 'ps_co', 'ck_no', 'ck_co']
row = o(0, 0, 50, 15, '$F{tk}', box=True, style='Dong', pad=3) + o(50, 0, 192, 15, '($F{cap} == 2 ? "    " : "") + $F{ten}', box=True, stretch=True, style='Dong', pad=3)
row += ''.join(o(xs[k + 2], 0, 90, 15, f'$F{{{c}}}.signum() != 0 ? $F{{{c}}} : null', al='Right', box=True, pat=SO, style='Dong', null=True) for k, c in enumerate(C))
tv = ''.join(f'<variable name="T_{c}" class="{N}" calculation="Sum"><variableExpression><![CDATA[$F{{cap}} == 1 ? $F{{{c}}} : null]]></variableExpression><initialValueExpression><![CDATA[java.math.BigDecimal.ZERO]]></initialValueExpression></variable>\n' for c in C)
ts = o(0, 0, 242, 16, '"Tổng cộng (theo tài khoản cấp 1)"', b=True, al='Center', box=True) + ''.join(o(xs[k + 2], 0, 90, 16, f'$V{{T_{c}}}', b=True, al='Right', box=True, pat=SO) for k, c in enumerate(C))
q = '''SELECT b.tk, b.ten, b.cap, round(dk_no) AS dk_no, round(dk_co) AS dk_co, round(ps_no) AS ps_no, round(ps_co) AS ps_co, round(ck_no) AS ck_no, round(ck_co) AS ck_co, CAST(NULL AS text) AS canhbao, d.*
FROM vn_fs_cdps(CAST($P{AD_CLIENT_ID} AS numeric), CAST($P{C_AcctSchema_ID} AS numeric), CAST($P{AD_ROLE_ID} AS numeric), CAST($P{AD_USER_ID} AS numeric), $P{AD_Org_ID}, CAST($P{DateAcct1} AS date), CAST($P{DateAcct2} AS date), $P{IsSummary}) b
CROSS JOIN vn_fs_donvi(CAST($P{AD_CLIENT_ID} AS numeric), CAST($P{AD_ROLE_ID} AS numeric), CAST($P{AD_USER_ID} AS numeric), $P{AD_Org_ID}) d ORDER BY b.tk, b.cap'''
bao_cao('VN_S06_DN', 782, True, (h, 32), [('tk', S), ('ten', S), ('cap', I)] + [(c, N) for c in C], q, t('BẢNG CÂN ĐỐI SỐ PHÁT SINH'), f'"Từ ngày " + {D("DateAcct1")} + " đến ngày " + {D("DateAcct2")}',
        t('Mẫu số S06 - DN'), row, (tv, ts), params='<parameter name="IsSummary" class="java.lang.String"/>\n')

# B09: mỗi loại dòng một dải riêng; số cột của bảng là 2, 4 hoặc 6
def dai(h, when, noi, tach='Prevent'): return f'<band height="{h}" splitType="{tach}"><printWhenExpression><![CDATA[{when}]]></printWhenExpression>\n{noi}</band>\n'
K = lambda *k: '(' + ' || '.join(f'"{x}".equals($F{{kieu}})' for x in k) + ')'
hang = dai(22, K('P'), o(0, 6, 535, 16, '$F{ten}', size=9, b=True, stretch=True)) + dai(19, K('M'), o(0, 5, 535, 14, '$F{ten}', b=True, stretch=True))
hang += dai(14, K('L'), o(0, 1, 535, 13, '$F{ten}', va='Top', stretch=True, pad=8), 'Stretch') + dai(14, K('X'), o(0, 1, 535, 13, '$F{ten}', va='Top', stretch=True, pad=8, i=True, color='#C00000'), 'Stretch')
for n, w0, w, sz in [(2, 315, 110, 8), (4, 195, 85, 7.5), (6, 127, 68, 6.5)]:
    dk = f'$F{{cot}} == {n} && '
    hh = 16 if n == 2 else 26
    hang += dai(hh, dk + K('H'), o(0, 0, w0, hh, '$F{ten}', b=True, al='Center', box=True, size=sz) + ''.join(o(w0 + k * w, 0, w, hh, f'$F{{h{k + 1}}}', b=True, al='Center', box=True, size=sz, null=True) for k in range(n)))
    so = lambda c: f'"T".equals($F{{kieu}}) || ($F{{{c}}} != null && $F{{{c}}}.signum() != 0) ? $F{{{c}}} : null'
    hang += dai(15, dk + K('D', 'C', 'T'), o(0, 0, w0, 15, '("C".equals($F{kieu}) ? "    - " : "") + $F{ten}', box=True, stretch=True, style='Dong', pad=3, size=sz) + ''.join(o(w0 + k * w, 0, w, 15, so(f'c{k + 1}'), al='Right', box=True, pat=SO, style='Dong', null=True, size=sz) for k in range(n)))
q = '''SELECT b.*, d.* FROM vn_fs_b09(CAST($P{AD_CLIENT_ID} AS numeric), CAST($P{C_AcctSchema_ID} AS numeric), CAST($P{AD_ROLE_ID} AS numeric), CAST($P{AD_USER_ID} AS numeric), $P{AD_Org_ID}, CAST($P{DateAcct1} AS date), CAST($P{DateAcct2} AS date), $P{VN_HideZero}) b
CROSS JOIN vn_fs_donvi(CAST($P{AD_CLIENT_ID} AS numeric), CAST($P{AD_ROLE_ID} AS numeric), CAST($P{AD_USER_ID} AS numeric), $P{AD_Org_ID}) d ORDER BY b.stt'''
bao_cao('VN_B09_DN', 535, False, ('', 0), [('stt', I), ('muc', S), ('kieu', S), ('cot', I), ('ten', S)] + [(f'c{k}', N) for k in range(1, 7)] + [(f'h{k}', S) for k in range(1, 7)] + [('canhbao', S)], q,
        t('BẢN THUYẾT MINH BÁO CÁO TÀI CHÍNH'), f'"Kỳ kế toán từ ngày " + {D("DateAcct1")} + " đến ngày " + {D("DateAcct2")}', f'{NAM} ? "Mẫu số B09 - DN" : "Mẫu số B09a - DN"', hang,
        params='<parameter name="VN_HideZero" class="java.lang.String"/>\n', nhom='<group name="Muc" minHeightToStartNewPage="80"><groupExpression><![CDATA[$F{muc}]]></groupExpression><groupHeader><band height="1"/></groupHeader></group>\n')
