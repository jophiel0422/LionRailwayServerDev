#!/usr/bin/env python3
"""把 server_repo/Centctrl.Api/Database/ 的腳本依檔名順序合成一支，交給 DBA 一次執行。

    python3 -I db/release/make_release.py <輸出檔名>              全部腳本，例：20261218_Centctrl.Api_初次套用.sql
    python3 -I db/release/make_release.py <輸出檔名> <腳本檔名>   只取這支之後的腳本（已執行到哪一支），用於補跑

輸出到 db/release/。檔頭列出各腳本的 SHA-256；UTF-8 含 BOM（SSMS 才會正確讀中文）、CRLF、不寫 USE。
"""
import glob
import hashlib
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = os.path.join(ROOT, 'server_repo', 'Centctrl.Api', 'Database')
OUT_DIR = os.path.join(ROOT, 'db', 'release')

SET_OPTIONS = [
    # 建立篩選索引需要的選項
    'SET ANSI_NULLS ON;', 'SET QUOTED_IDENTIFIER ON;', 'SET ANSI_PADDING ON;', 'SET ANSI_WARNINGS ON;',
    'SET ARITHABORT ON;', 'SET CONCAT_NULL_YIELDS_NULL ON;', 'SET NUMERIC_ROUNDABORT OFF;', 'SET NOCOUNT ON;',
]


def main():
    if len(sys.argv) not in (2, 3):
        sys.exit(__doc__)
    files = sorted(glob.glob(os.path.join(SRC, '*.sql')))
    title = '初次套用：server_repo/Centctrl.Api/Database/ 的全部腳本'
    if len(sys.argv) == 3:
        done = sys.argv[2]
        if done not in [os.path.basename(f) for f in files]:
            sys.exit(f'找不到腳本 {done}')
        files = [f for f in files if os.path.basename(f) > done]
        if not files:
            sys.exit(f'{done} 之後沒有新的腳本')
        title = f'補跑：server_repo/Centctrl.Api/Database/ 中 {done} 之後的腳本'
    lines = [
        f'/* Centctrl.Api {title}，依檔名順序合併成一支。',
        '   - 每段都可重複執行（先檢查物件是否存在），重跑或中途失敗後再跑都不會出錯。',
        '   - 請在 CENTCTRLAPI 的資料庫上執行（本檔不寫 USE，請先選好資料庫）。',
        "   - 檔案為 UTF-8（含 BOM），角色名稱等中文字串以 N'...' 寫入。",
        '   - 各段腳本與內容的 SHA-256：',
    ]
    for f in files:
        lines.append(f'       {os.path.basename(f)}  {hashlib.sha256(open(f, "rb").read()).hexdigest()}')
    lines += ['*/', *SET_OPTIONS, 'GO']
    for f in files:
        name = os.path.basename(f)
        body = open(f, 'rb').read().decode('utf-8-sig').replace('\r\n', '\n').rstrip('\n')
        lines += ['', '-- ' + '=' * 70, '-- ' + name, '-- ' + '=' * 70, f"PRINT N'▶ {name}';", 'GO', *body.split('\n'), 'GO']
    lines += ['', "PRINT N'✓ 全部完成';", 'GO']
    out = os.path.join(OUT_DIR, sys.argv[1])
    with open(out, 'wb') as fh:
        fh.write(b'\xef\xbb\xbf' + '\r\n'.join(lines).encode('utf-8') + b'\r\n')
    print(f'{out}（{len(files)} 支腳本）')


if __name__ == '__main__':
    main()
