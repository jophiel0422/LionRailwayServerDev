"""把台鐵介接規格 xlsx 抽成撰寫 mock 用的精簡 md。

用法（需 openpyxl）：
    python extract_spec.py <xlsx> <out.md>

只保留：加解密、共用 header、14 支 API（TRH001~009、101~105）的路徑／Request Body／Response Body／其他說明、
代碼表（含錯誤代碼）。不含：版本歷程、SFTP 帳密、報表檔（TRH2xx/3xx）。
"""
import re
import sys

import openpyxl

API_SHEETS = [f"TRH00{i}" for i in range(1, 10)] + [f"TRH10{i}" for i in range(1, 6)]
SKIP_SECTIONS = ("Request 欄位說明(Header)", "Request 欄位說明 (Header)", "Response 欄位說明(Header)",
                 "Response 欄位說明 (Header)", "Request Sample", "Response Sample", "介接說明")


def s(v):
    """儲存格值 → 字串（整數 float 去 .0，換行改 <br>，| 跳脫）。"""
    if v is None:
        return ""
    if isinstance(v, float) and v.is_integer():
        v = int(v)
    if isinstance(v, bool):
        v = "true" if v else "false"
    return str(v).strip().replace("|", "\\|").replace("\n", "<br>")


def api_section(ws):
    out = []
    title = s(ws["A1"].value)
    out.append(f"## {title}\n")
    url = None
    for row in ws.iter_rows(min_row=1, max_row=15):
        if s(row[0].value).startswith("服務判別方式"):
            url = s(row[1].value)
    if url:
        test = re.search(r"測試：(\S+?)(?:<br>|$)", url)
        out.append(f"- 測試 URL：`{test.group(1) if test else url}`\n")

    section, skipping, table_open, note_lines = None, True, False, []
    for row in ws.iter_rows(min_row=2):
        cells = [s(c.value) for c in row[:8]]
        a = cells[0]
        nonempty = [c for c in cells if c]
        if not nonempty:
            continue
        # 區段標題：A 欄為標題字樣，且沒有 TYPE 欄（部分標題列右側會多一格內部類別名稱）
        is_heading = a and not a.startswith("[") and not cells[2] and (
            "欄位說明" in a or (len(nonempty) == 1 and a in ("其他說明", "Request Sample", "Response Sample", "介接說明")))
        if is_heading:
            a = re.sub(r"\s+\(", "(", a)  # 「Request 欄位說明 (Body)」→「Request 欄位說明(Body)」
            section = a
            skipping = any(a.startswith(x) for x in SKIP_SECTIONS)
            table_open = False
            if not skipping:
                if a == "其他說明":
                    out.append("\n### 其他說明\n")
                else:
                    out.append(f"\n### {a}\n")
            continue
        if skipping:
            continue
        if section == "其他說明":
            if a and a != "無":
                out.append("\n".join(x for x in " ".join(nonempty).split("<br>")) + "\n")
            continue
        if a == "欄位代碼":
            continue
        if a == "無":
            out.append("（無）")
            continue
        if a and cells[1]:
            # 部分區段沒有「欄位代碼」表頭列，遇到第一筆欄位時補表頭
            if not table_open:
                out.append("| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |")
                out.append("|---|---|---|---|---|---|")
                table_open = True
            desc = "<br>".join(x for x in (cells[4], cells[5]) if x)
            out.append(f"| `{a}` | {cells[1]} | {cells[2].replace('<br>', ' ')} | {cells[3]} | {desc} | {cells[7] if len(cells) > 7 else ''} |")
    return "\n".join(out) + "\n"


def code_tables(ws):
    heads = []
    for row in ws.iter_rows():
        for c in row:
            if isinstance(c.value, str) and c.value.strip().endswith("代碼表"):
                heads.append((c.row, c.column, c.value.strip()))
    out = ["## 代碼定義\n"]
    for r, col, name in heads:
        hdr = [s(ws.cell(r + 1, col + i).value) for i in range(4)]
        width = 2
        if name == "錯誤代碼表":
            width = 3
        if name == "合作業者ID代碼表":
            width = 4
        out.append(f"### {name}\n")
        out.append("| " + " | ".join(hdr[:width]) + " |")
        out.append("|" + "---|" * width)
        rr = r + 2
        while True:
            vals = [s(ws.cell(rr, col + i).value) for i in range(width)]
            if not vals[0] or vals[0].endswith("代碼表"):
                break
            out.append("| " + " | ".join(vals) + " |")
            rr += 1
        out.append("")
    return "\n".join(out)


def crypto(ws):
    out = ["## 加解密規範\n", "| 項目 | 規範 | 說明 |", "|---|---|---|"]
    for row in ws.iter_rows(min_row=2):
        cells = [s(c.value) for c in row[:3]]
        if cells[0] == "步驟":
            break
        if cells[0]:
            out.append(f"| {cells[0]} | {cells[1]} | {cells[2]} |")
    return "\n".join(out) + "\n"


def main(xlsx, out_md):
    wb = openpyxl.load_workbook(xlsx, data_only=True)
    parts = [
        "# 台鐵 TRH 介接規格（mock 用精簡版）\n",
        f"> 來源：`{xlsx.split('/')[-1]}`（以 `extract_spec.py` 自動抽取，勿手改；規格更新時重跑）  ",
        "> 只保留撰寫 mock 需要的內容：加解密、共用 header、14 支 API 的 Body 欄位與其他說明、代碼表。\n",
        "## 共用電文格式\n",
        "- 一律 `POST {BaseUrl}{path}`，`Content-Type: application/json`",
        "- Request：`{ \"header\": { transCode, extSrcId, encryptKey, iv }, \"body\": \"<Base64(AES-GCM 密文+16 bytes tag)>\" }`",
        "- Response：`{ \"header\": { systemDateTime(yyyyMMddHHmmss), msgCode, msgDesc, iv }, \"body\": \"<Base64(密文+tag)>\" }`",
        "- `msgCode == \"000000\"` 才成功；**不為 000000 時沒有 body**",
        "- Response body 用 Request 的同一把 AES 金鑰 + Response header 的新 iv 加密\n",
        crypto(wb["加解密規範"]),
    ]
    for name in API_SHEETS:
        parts.append(api_section(wb[name]))
    parts.append(code_tables(wb["代碼定義"]))
    with open(out_md, "w", encoding="utf-8") as f:
        f.write("\n".join(parts))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
