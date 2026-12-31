# 本機 DB 結構與資料的變動

本機資料庫 `Centctrl` 由三個來源組成，依序套用：測試站 dump（`db/dump/`，`load-dump.sh` 載入）、本機補丁（`db/patches/`）、新程式的結構腳本（repo 的 `server_repo/Centctrl.Api/Database/`）。後兩者與本機資料 `db/seeds/` 都由 `./db/apply-patches.sh` 依序套用（patches → repo 腳本 → seeds），`load-dump.sh` 重建後也會自動執行。測試資料庫 `CentctrlTest` 每次由 `db/test-db.sh` 以 dump 的結構檔加上這兩類腳本重建，不含資料。

## 補結構

repo 的舊程式新增了資料表，卻沒附建表 SQL 時，在 `db/patches/` 補一支 `yyyyMMdd_說明.sql`，依實體類別與 repository 推導欄位，並在檔頭註明是推導的、非正式 DDL。這是本機補丁，不進 repo；之後 dump 有了這張表，就刪掉補丁。

團隊其他人提供的 DB patch（例如 `20261218_HolidayCalendar.sql`）也放 `db/patches/`，檔名改成 `yyyyMMdd_說明.sql`，內容維持原檔不改。它只給本機用，不放進 `Centctrl.Api/Database/`，也不併入 `db/release/` 的合併腳本；測試站與正式區由提供者自行處理。

新程式（`Centctrl.Api`）自己的結構變更，例如新表或索引，不放 `db/patches/`，依 `docs/NEW_ARCHITECTURE.md` D14 寫在 repo 的 `Centctrl.Api/Database/`，命名、可重複執行、送 DBA 的規則都在 D14。

本機需要、但依賴新程式結構腳本建好的表才能寫入的資料，放 `db/seeds/yyyyMMdd_說明.sql`，在 repo 腳本之後套用；不進 repo。

三類腳本都必須可重複執行（先檢查物件是否存在）。寫好後執行 `./test-local.sh`：它會先以 `./db/apply-patches.sh` 套用到 `Centctrl`，再重建 `CentctrlTest` 跑測試。測試只連 `CentctrlTest`，所以腳本沒套用到 `Centctrl` 時測試照樣通過，主程式（前端開發也連它）卻會因缺欄位回 500；2026-12-16 ApiCallLog 新欄位就發生過。不經 `test-local.sh` 套用時，`Centctrl` 與 `CentctrlTest` 都要套用。

## 交給 DBA 的合併腳本

測試站與正式區由 DBA 手動執行。用 `db/release/make_release.py` 把 `Centctrl.Api/Database/` 的腳本依檔名順序合成一支，產出在 `db/release/`，檔頭列出每支腳本的 SHA-256：

```bash
python3 -I db/release/make_release.py <yyyyMMdd>_Centctrl.Api_<說明>.sql [已執行到的腳本檔名]
```

省略第二個參數時包含全部腳本；給了就只取它之後的腳本，用於補跑。產出檔要留著，它是送出的紀錄。已在 `db/release/` 中的腳本不再修改，修正寫新的一支。

## 測試站 dump 更新

測試站 dump 由對方用 SSMS 產生，編碼是 UTF-16。收到新檔時先檢查再替換，不要直接載入。

### 檢查

結構檔 `CentralAPI_DB.sql` 要有 `CREATE ... INDEX`。2026-12-11 那版曾因沒勾「編寫索引的指令碼」而缺所有非叢集索引，只剩主鍵與表定義內的 UNIQUE 約束。資料檔要涵蓋每張表的 INSERT，特別是 Order：Order 資料曾另外放在 `CentralAPI_DB_DATA_Order.sql`。有缺時先請使用者向對方要，不用舊 dump 的內容拼湊。

檢查時轉成 UTF-8 再 grep，例如 `iconv -f UTF-16LE -t UTF-8 <檔案> | grep -oE '^INSERT \[dbo\]\.\[[^]]+\]' | sort | uniq -c` 可列出各表筆數。資料檔含旅客、訂單個資，只統計，不印出內容。

### 替換

`db/load-dump.sh` 固定讀 `db/dump/` 的三個檔名：`CentralAPI_DB.sql`（結構與索引）、`CentralAPI_DB_DATA.sql`（資料）、`CentralAPI_DB_DATA_Order.sql`（Order 資料）。對方給的檔名或拆法不同時，改名對應或調整腳本。替換前把舊檔移到 `db/dump/old_yyyyMMdd/`（日期為舊檔的匯出日），新檔權限設 600。舊檔只用於新檔載入失敗時退回，載入驗證與測試都通過後就刪掉 `old_yyyyMMdd/`（含個資，不長期保留）。

新 dump 已包含的資料表或索引，刪掉 `db/patches/` 中對應的補丁，以 dump 為準。

### 載入與驗證

執行 `./db/load-dump.sh --yes`。腳本會整個 DROP 資料庫 `Centctrl` 再重建；結構檔以 `IF NOT EXISTS` 建表，不先清空資料庫就不會重建。外鍵在匯入期間暫停，匯完以 `WITH CHECK` 重新啟用，資料對不上會報錯。

載入後核對各表筆數與 dump 的 INSERT 數一致（DataProtectionKeys 刻意不匯入，筆數為 0），且 `sys.foreign_keys` 沒有 `is_not_trusted` 或 `is_disabled` 的外鍵。最後跑 `./test-local.sh`。做完執行 `/db down`。

dump 的格式若和上次不同（例如建表寫法、檔案拆分方式），先比對差異並向使用者說明，再調整 `load-dump.sh` 與 `test-db.sh`。
