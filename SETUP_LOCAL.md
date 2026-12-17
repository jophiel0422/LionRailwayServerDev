# CENTCTRLAPI 本機運行清單（macOS，離線開發機）

目標：在**連不到公司網路**的開發筆電上，把 `server_repo/LionTech.InAPI.CENTCTRLAPI` 跑起來，能開 Swagger、能打 API、能讀寫本機 DB。

- 工作目錄：`railway_server/`（本文件、本機設定、本機套件放這裡，不進 repo）
- 程式 repo：`railway_server/server_repo/`（分支 `testing`）
- 兩台電腦：
  - **開發機（本機）**：arm64 Mac，連不到公司（Azure DevOps、DB、SERP、SFTP 皆不通）
  - **發佈機**：可連公司，負責把需要的東西帶過來
- 狀態標記：`[ ]` 未做 / `[x]` 完成 / `[!]` 卡住 / `[~]` 不需要

---

## 本機連不到公司 → 每個相依的替代方案

| 相依 | 原本 | 本機替代 |
|------|------|----------|
| 私有套件 `LionTech.AspNetCore.InApi` 8.26.8.1、`LionTech.Utility` 1.24.3.2 | 公司 Azure Artifacts feed | 從發佈機複製 `.nupkg` → 本機資料夾 feed |
| SQL Server（`CENTCTRLAPI`） | 公司 DB | Docker 跑 SQL Server，自建 schema |
| SQL Server（`MRP`） | 公司 DB | **不需要**：程式中沒有任何地方使用 `DbSource.MRP` |
| 連線字串（加密） | `Security.Decrypt` 解公司那組 | 用 `LionTech.Utility` 加密本機連線字串，以本機設定覆寫 |
| SSO 登入（SERP） | `userp.liontravel.com` | 待決定（見第 7 節） |
| 台鐵 SIT API、SFTP | 外部／內網 | 本機不測；相關功能預期失敗 |
| Teams webhook | Power Automate（公網） | 關閉，避免本機錯誤推到測試頻道 |

---

## 1. 在發佈機準備（帶過來的東西）

- [x] 1.1 **私有套件 `.nupkg`**（2026-11-27 收到，58 個，已放入 `_packages/`）：發佈機 build 過本專案後，套件會在 NuGet 快取裡
  - Windows：`%USERPROFILE%\.nuget\packages\`
  - macOS：`~/.nuget/packages/`
  - 複製以下資料夾裡的 `.nupkg`（每個版本資料夾裡各有一個）：
    - `liontech.aspnetcore.inapi/8.26.8.1/`
    - `liontech.utility/1.24.3.2/`
    - **其他所有 `liontech.*` 資料夾**（上面兩個可能還依賴別的內部套件，如 `LionTech.AspNetCore.WebApi`；全部帶最保險）
- [x] 1.2 **測試站資料 dump**（2026-11-26 取得，已移至 `db/dump/`，見第 5 節）
  - 首選 `.bak`：`BACKUP DATABASE ... TO DISK = '...bak' WITH COPY_ONLY, COMPRESSION`
    - `COPY_ONLY` 不影響測試站既有備份鏈
    - 本機用 `2022-latest` 還原（版本 ≥ 16.0.4315 即可）
  - 替代：`.bacpac`（SSMS「匯出資料層應用程式」）或 Generate Scripts（schema + data）
  - 放 `railway_server/db/dump/`；含旅客／訂單資料，**不進任何 repo、不外傳**
- [~] 1.2b 不需要（已取得 dump）：**（若無 dump）DB schema**：從公司測試區 DB 匯出建表腳本，比照文件手建準確（含 sequence `seq_Request`、`seq_Order` 與預設值）
  - SSMS：資料庫右鍵 → Tasks → Generate Scripts → 選全部資料表與 Sequences → 存成 `.sql`
  - 可順便匯出 `SystemCodes`、`TraStaid` 兩張代碼表的資料（「Types of data to script」選 Schema and data）
- [x] 1.3 **netpages**（2026-11-30 取得：只有 `systemdomain.json`，系統代碼→網域對照表，無機密；放 `railway_server/netpages/`）
  - 程式碼完全沒用到；只出現在 `appsettings.Development.json` 的 `Settings:LayoutTempPath`（`E:\netpages`）→ 由公司框架 `LionTech.AspNetCore.InApi` 讀取，用途待套件到手後確認（推測為共用版型／頁面範本）
  - repo 裡的 `docs/netpages` 是**另一個 git repo 被誤 commit 成 gitlink**（mode 160000，指向 commit `3ec48e6`，但沒有 `.gitmodules`）→ clone 下來是空資料夾，內容不在本 repo
  - 待辦：向同事要 `E:\netpages` 整個資料夾（或其 git repo 位址）；先以空資料夾 `railway_server/netpages/` 代替，主程式能跑後確認是否必要
- [~] 1.4 不需要（檔案直接放入各自目錄）

## 2. 整理 repo 狀態

- [x] 2.1 確認 567 個「已修改」檔案只是換行差異（repo 內存 LF、工作區為 CRLF，忽略換行後無差異）
- [x] 2.2 設定 `core.autocrlf true`（2026-11-26 完成，`git status` 已乾淨）
  - 原因：`.editorconfig` 規定 `end_of_line = crlf`，團隊為 Windows 開發；設 `true` 與同事一致——工作區 CRLF、commit 時自動轉回 LF
  - 只改 repo 的 `.git/config`，未動任何檔案
  ```bash
  git -C server_repo config core.autocrlf true
  ```

## 3. 安裝 .NET 10 SDK

- [x] 3.1 安裝（2026-11-26）：SDK **10.0.404**、runtime 10.0.15，位於 `~/.dotnet`
  - Homebrew `dotnet-sdk` 已是 11.0，只帶 .NET 11 runtime，跑不了 net10 專案 → 改用微軟官方腳本（免 sudo）
  ```bash
  curl -fsSL https://dot.net/v1/dotnet-install.sh | bash -s -- --channel 10.0 --install-dir "$HOME/.dotnet"
  ```
- [x] 3.2 加入 shell 設定 `~/.zprofile`（2026-11-26 完成）
  ```bash
  export DOTNET_ROOT="$HOME/.dotnet"
  export PATH="$DOTNET_ROOT:$DOTNET_ROOT/tools:$PATH"
  ```
- [x] 3.3 開新終端機驗證 `dotnet --list-sdks` 出現 `10.0.404`

## 4. 本機套件來源（需 1.1）

- [x] 4.0 已建立 `railway_server/NuGet.Config`（nuget.org ＋ `_packages/`），在 `server_repo` 內 `dotnet nuget list source` 確認兩個來源都生效（2026-11-26）
  - 專案層級 restore 確認**直接缺的只有** `LionTech.AspNetCore.InApi`、`LionTech.Utility`（相依的其他內部套件要等拿到 .nupkg 才知道）
  - ⚠ 對 `.sln` restore 會失敗：方案檔參考了 repo 外的 `..\CENTCTRL\LionTech.EDIService.*` 兩個專案（已記入 TEAM_REPORT C6）→ 一律對 `.csproj` 操作
- [x] 4.1 把所有 `.nupkg` 放進 `railway_server/_packages/`
- [x] 4.2 在**工作目錄根**建 `railway_server/NuGet.Config`（nuget.org + `_packages`）。
  `dotnet restore` 會由方案資料夾往上找設定檔，所以放在 repo 外層即可生效，不必改 repo。
- [x] 4.3 Restore + Build（對專案，不對 .sln；2026-11-27：0 錯誤）
  ```bash
  dotnet build server_repo/LionTech.InAPI.CENTCTRLAPI/LionTech.InAPI.CENTCTRLAPI.csproj
  ```
  若出現「找不到 LionTech.xxx」→ 回 1.1 補帶該套件。

## 5. 本機 SQL Server（Docker）

> 決定（2026-11-26）：Docker 跑 SQL Server 2022，不用 MySQL（程式寫死 `SqlConnection`，數十個檔案用 T-SQL 專屬語法）。
> 定序對齊測試站 `s-db-erp2-03`（SQL Server 2022 Developer 16.0.4315.2）：`Chinese_Taiwan_Stroke_CI_AS`。

**用法（要用才開，用完關掉）**

在 Claude Code 對話中：`/db`（或 `/db up`）開啟、`/db down` 關閉、`/db status` 查狀態（`.claude/commands/db.md` → `db/db.sh`）。終端機也可直接跑 `./db/db.sh [up|down|status]`，或用底下兩支腳本：
```bash
./db/start-mssql.sh
```
```bash
./db/stop-mssql.sh --all
```
- `start`：Docker Desktop 沒開會自動開 → 啟動容器 → 確保 `Centctrl` 資料庫存在 → 印出版本與定序
- `stop`：只停容器；`--all` 連 Docker Desktop 一起關，釋放全部記憶體
- 連線：`127.0.0.1,1433`，帳號 `sa`，密碼在 `railway_server/.env.local`（權限 600，勿外傳）

**容器設定**（`db/start-mssql.sh`）
- 映像 `mcr.microsoft.com/mssql/server:2022-latest`（amd64，經 Rosetta 執行），實際版本 16.0.4325.4
- 容器 `centctrl-mssql`，只綁 `127.0.0.1:1433`
- `--restart no`：不會隨 Docker 自動啟動
- 記憶體：SQL Server 上限 2GB（`MSSQL_MEMORY_LIMIT_MB=2048`，官方最低需求）、容器上限 2.5GB；閒置約 0.9GB
- 資料存在具名 volume `centctrl-mssql`：停容器、關 Docker、刪容器都不會遺失（已實測完整關閉再開啟，資料仍在）
- ⚠️ 會遺失資料的情況：`docker volume rm centctrl-mssql`、Docker Desktop「Clean / Purge data」、移除 Docker Desktop

- [x] 5.1 Docker Desktop 4.26.1，Rosetta 已開
- [x] 5.2 建立容器與 `.env.local`（2026-11-26）
- [x] 5.3 建立資料庫 `CENTCTRLAPI`（定序 `Chinese_Taiwan_Stroke_CI_AS`）
- [x] 5.4 匯入測試站 dump（2026-11-26）
  ```bash
  ./db/load-dump.sh --yes
  ```
  - **資料庫名稱改為 `Centctrl`**（與測試站相同；原先建的空庫 `CENTCTRLAPI` 已刪除）→ 第 6 節本機連線字串的 Database 用 `Centctrl`
  - `db/dump/`（權限 600，含旅客／訂單資料，勿外傳、勿進 repo）：
    - `CentralAPI_DB.sql`：測試站實際表結構，29 張表（比 `TRH_DB_Schema.md` 多 `FilesLog`、`opagm20`、`train_fare`）
    - `CentralAPI_DB_DATA.sql`：資料，約 13 萬筆（`train_fare` 9.3 萬、`opagm20` 2.3 萬）
    - `TRH_DB_Create.sql`：早期 12 表設計腳本，僅供參考，**不使用**
  - 腳本處理：補建 dump 缺少的 sequence（`seq_Request`／`seq_Order`）並調到現有最大單號 +1（目前下一號 809／928）；**不匯入 `DataProtectionKeys`**（測試站 Cookie 金鑰）；sqlcmd 需 `-I`（篩選索引要 QUOTED_IDENTIFIER ON）
  - 會 DROP 後重建全部資料表，可重複執行；匯入約 2 分鐘
  - 驗證：22 張有資料的表筆數與 dump 完全一致
- [x] 5.5 代碼表已帶到（`SystemCodes` 200 筆、`TraStaid` 484 筆）
- [x] 5.6 Docker Desktop VM 記憶體 8GB → 4GB（2026-11-26，改 `~/Library/Group Containers/group.com.docker/settings.json` 的 `memoryMiB`，原檔備份為 `settings.json.bak-20261126`）

## 6. 本機設定覆寫（不改 repo 的 appsettings）

用環境變數或 user-secrets 覆寫，放在 `railway_server/` 的啟動腳本裡。

| 設定鍵 | repo 預設 | 本機值 |
|--------|-----------|--------|
| `CENTCTRLAPI:connectionString` | 公司 DB（加密） | 本機 Docker DB，**用 `LionTech.Utility` 加密後的字串**（4.3 完成後寫小工具產生） |
| `Logging:File:Path` | `E:\FileData\CENTCTRLAP\` | `railway_server/_logs/` 的絕對路徑 |
| `TRH:BaseUrl` | 台鐵 SIT | `http://127.0.0.1:6706/tra-service-ext/trhagent/`（trh_mock） |
| `TRH:KeyName` | `sit_lionTravel_public_key.pem` | `trh_mock/keys/local_public.pem` 的絕對路徑 |
| `SerpVerification:BaseUrl` | SERP 正式 | `http://127.0.0.1:6705/Home/SSOLoginAuthorizationResult`（serp_mock） |
| `Settings:LayoutTempPath` | `E:\netpages` | netpages 的本機絕對路徑 |
| `Logging:Teams:Webhook` | 測試區頻道 | 空字串 |
| `TeamsWebhook:Enabled`、`TeamsWebhookInternal:Enabled` | `true` | `false` |

- [x] 6.0 `run-local.sh` 已寫好（2026-11-26）：所有本機覆寫以環境變數設定，`./run-local.sh --check` 列出檢查結果與覆寫值
  - 額外：`Logging:File:Path` 也是上傳檔根目錄 → `_data/fileroot/`；`TRHSftp` 指向本機不存在的埠，避免誤傳到台鐵共用測試 SFTP
- [x] 6.1 套件到手後執行 `./tools/conn_encrypt.sh` 產生加密連線字串（寫入 `.env.local`；其中 `Security.Encrypt` 為推測的 API 名稱，需確認）
- [x] 6.2 啟動腳本 `run-local.sh`（自動開 DB 與 mock；`--no-deps` 略過）

## 7. 登入驗證（SERP 不通，需決定做法）

> **假服務開關**：`/mock`（或 `/mock up`）啟動 serp_mock＋trh_mock、`/mock down` 關閉、`/mock status`、`/mock logs`；可加 `serp`／`trh` 只操作其一。底層 `tools/mock.sh`，背景執行，log 在 `_logs/`。

除了 `Schedule`、`Tickets.GetETicket`、`InApi` 與 TRH 系列，所有 API 預設要登入，本機無法走 SERP SSO。選項：

| 方案 | 做法 | 改 repo？ | 缺點 |
|------|------|-----------|------|
| A. 設定放行 | 本機覆寫 `Auth:AnonymousControllers`，把要測的 controller 加進去 | 否 | 沒有登入者，用到 `ICurrentUser` 的功能會拿不到員編 |
| B. 開發用假登入 | 新增僅 `Development` 環境生效的端點，直接建立 Cookie（模擬指定員編） | 是（需與團隊確認） | 要確保正式環境不會啟用 |
| C. 模擬 SERP | 本機起假的 SERP 驗證服務，覆寫 `SerpVerification:BaseUrl` 指過去 | 否 | 要先了解 SERP 回應格式 |

**評估結果（2026-11-26，讀過程式碼）：建議方案 C**

- SERP 驗證只是一支 `GET {SerpVerification:BaseUrl}?UserID=..&SystemID=..&SessionID=..`，回固定格式 JSON：
  ```json
  { "IsAuthorized": "Y", "Data": { "UserNM": "", "UserEMail": "", "UserUnitID": "", "UserTeamID": "" } }
  ```
  → 假服務只要回這段 JSON，幾十行就能做完；放 `railway_server/serp_mock/`，repo 不動。
- 走的是**真實登入流程**：`SerpSingleSignOnService` → `CookieSignInService` 發 Cookie → 寫 `ApiCallLog`，Claims 完整。
- 方案 A 不適合：33 個檔案用到 `ICurrentUser`，沒登入者會大量出錯。
- 方案 B 要改 repo，且有誤上正式環境的風險。
- `DbPrincipalValidator` 目前固定回 true，不查 DB，不會擋假帳號。

- [x] 7.1 確認方案：**C（2026-11-26 決定）**
- [x] 7.1a（2026-11-26 完成，curl 驗證成功／預設／拒絕三種情境）建立 `railway_server/serp_mock/`：.NET 10 單檔程式 `app.cs`（`dotnet run serp_mock/app.cs`，說明見 `serp_mock/README.md`），監聽 `http://127.0.0.1:6705`，任何 UserID 皆回 `IsAuthorized: "Y"`；姓名／單位等可用設定檔調整
- [x] 7.1b（已寫入 run-local.sh）本機覆寫 `SerpVerification:BaseUrl=http://127.0.0.1:6705/Home/SSOLoginAuthorizationResult`
- [x] 7.2 實作並驗證（2026-11-30 以 curl 驗證 Cookie 寫入與驗證；瀏覽器尚未實測）：登入後 `CENTCTRL.Auth` Cookie 有寫入（Cookie 為 `Secure`，本機 http 下 Chrome 對 `localhost` 通常放行；若不行改用 https）

## 7b. 台鐵 TRH API（是否需要 mock）

**盤點（2026-11-26）**
- 14 支對外呼叫：TRH001~009（訂票／確認／取消／退票試算與確認／換票種試算與確認／查訂單／查餘座）、TRH101~105（行程、影音、可售車站）
- 全走 `ApiClientHelper.PostAsync`：AES-256-GCM 加密 body，AES 金鑰用**台鐵 RSA 公鑰**（`Keys/sit_lionTravel_public_key.pem`）以 OAEP-SHA256 加密；回應以同一把 AES 金鑰 + 新 IV 加密
- 網路：本機 TCP 可連到台鐵 SIT（`t4service-ext.sit.railway.gov.tw:443`）與 SFTP（`210.242.36.163:22`）；**但應用層是否有 IP 白名單未知**

**建議順序**
1. 主程式能跑後，先打一支唯讀查詢（TRH105 `querySellingSta` 或 TRH009 查餘座）直連 SIT
   - 通 → 暫不需要 mock；但訂票類（TRH001/002）會在 SIT 真的佔位，需與團隊協調
   - 不通（WAF／白名單） → 做 mock
2. 想離線、可重複、可造錯誤情境時，再做 `trh_mock/`

**mock 可行性（不改 repo）**
- mock 無法拿台鐵私鑰 → 自產一組 RSA 金鑰，公鑰給主程式、私鑰給 mock
- `AesHelper` 以 `Path.Combine(..., "Keys", keyName)` 讀金鑰；`keyName` 給**絕對路徑**時會直接使用 → 本機設 `TRH:KeyName=/…/railway_server/trh_mock/keys/local_public.pem` 即可，不必把金鑰放進 repo
- `TRH:BaseUrl` 指向 mock；回應由 `trh_mock/app.cs` 依請求動態產生（有訂單狀態），情境在 `trh_mock/scenarios.json` 切換

- [x] 7b.1 試打 SIT 唯讀 API（2026-11-26，`tools/trh_probe/probe.cs`，加密流程與主程式相同，TRH105 只送一次）
  - 結果：TCP 與 TLS 握手成功，但送出 HTTP 請求後**20 秒無任何回應**（GET 根路徑也一樣）
  - 判斷：應用層靜默丟棄 → 極可能是**來源 IP 白名單**（白名單應為公司對外 IP）
  - 結論：**本機無法直連台鐵 SIT，需要 `trh_mock/`**
- [x] 7b.2a 取得新版台鐵規格（26.11.1，2026-11-10），放 `docs/trh_spec/`；mock 用精簡版 `docs/trh_spec/TRH_API_MOCK_REF.md`，規格與程式差異見 `docs/trh_spec/README.md`
- [x] 7b.2 建立 `trh_mock/`（2026-11-26，說明見 `trh_mock/README.md`）
  - 啟動 `dotnet run trh_mock/app.cs`（`http://127.0.0.1:6706`），14 支 API 全支援，訂單有狀態可走完整流程
  - 自產 RSA 金鑰 `trh_mock/keys/`；情境（錯誤碼／WAF／500／逾時／前 N 次失敗）由 `trh_mock/scenarios.json` 切換
  - 端對端測試 `dotnet run trh_mock/test/flow.cs`：20/20 通過；情境切換另以 probe 驗證
- [x] 7b.3 主程式改指向 mock（2026-11-30 TRH105 實測通過）（第 6 節：`TRH:BaseUrl`、`TRH:KeyName`），待主程式可編譯後實測

## 8. 啟動與驗證

- [x] 8.1 執行 `run-local.sh`，監聽 `http://127.0.0.1:6704`
- [x] 8.2 `http://127.0.0.1:6704/api/health` → `Healthy`
- [x] 8.3 `http://127.0.0.1:6704/api/swagger` 可開（108 個路徑）
- [x] 8.4 `DataProtectionKeys` 表有寫入金鑰（代表 DB 連線、解密都正常）
- [x] 8.5 打一支讀寫 DB 的 API 成功（2026-11-30：serp_mock 登入取得 Cookie；未登入 401；`QueryRequestList` 筆數與 DB 一致；`TRH105` 經 trh_mock 往返成功並寫入 `ApiCallLog`）
- [x] 8.6 `dotnet test` 通過（2026-11-30：62/62，不需 DB 或 mock）
  ```bash
  dotnet test server_repo/LionTech.InAPI.CENTCTRLAPI.Tests/LionTech.InAPI.CENTCTRLAPI.Tests.csproj
  ```
  Tests 專案不在 `.sln` 內，必須直接指定 csproj

## 本機做不到的（需在發佈機測）

- 台鐵 TRH API 實際呼叫（`/api/test/page` 測試台）
- SFTP 上傳
- 真正的 SERP SSO 登入
- 與公司 DB 實際資料比對

---

## 已知風險／待辦

> 需回報團隊的事項統一記在 [TEAM_REPORT.md](TEAM_REPORT.md)。

- `appsettings.json` 註解含正式區 SFTP 明碼密碼 → 建議移出設定檔並更換。
- 連線字串的加解密金鑰在 `LionTech.Utility` 套件內，等同可解。
- 本機建的 schema 可能與公司 DB 有落差（若沒拿到 1.2 的腳本）。

## 進度紀錄

| 日期 | 步驟 | 結果／備註 |
|------|------|-----------|
| 2026-11-26 | 盤點專案 | 建立清單 |
| 2026-11-26 | 調整 | 改為離線開發機版本（套件、DB、登入改本機替代） |
| 2026-11-26 | 決定 | DB 用 Docker SQL Server 2022 + 具名 volume（尚未執行，討論完再開始） |
| 2026-11-26 | 決定 | 登入採方案 C：工作目錄 `serp_mock/` 假 SERP 服務（尚未建立） |
| 2026-11-26 | 進行中 | 私有套件已向同事索取；DB dump 待取得 |
| 2026-11-26 | 完成 | 2. 設定 core.autocrlf true，git status 乾淨 |
| 2026-11-26 | 完成 | 3.1 .NET SDK 10.0.404 安裝於 ~/.dotnet（PATH 待設定） |
| 2026-11-26 | 完成 | 3.2 PATH 加入 ~/.zprofile，login shell 驗證 dotnet 可用 |
| 2026-11-26 | 完成 | 7.1a serp_mock 建立並以 curl 驗證；登入端點為 /api/Common/SerpSingleSignOn |
| 2026-11-26 | 完成 | 5. SQL Server 容器與 CENTCTRLAPI 資料庫建立；start/stop 腳本，要用才開；資料持久化已驗證 |
| 2026-11-26 | 完成 | 5.6 Docker VM 記憶體調為 4GB，SQL Server 正常啟動 |
| 2026-11-26 | 評估 | 台鐵 API mock：SIT 網路可通，先試直連；需要時以自產金鑰做 trh_mock（不改 repo） |
| 2026-11-26 | 測試 | 直連台鐵 SIT：TLS 通但 HTTP 無回應（疑 IP 白名單）→ 需要 trh_mock |
| 2026-11-26 | 完成 | 5.4 匯入測試站 dump 至本機 Centctrl（29 表、筆數一致）；dump 移至 db/dump |
| 2026-11-26 | 完成 | 新版台鐵規格抽成 docs/trh_spec/TRH_API_MOCK_REF.md；比對出 TRH008/009/101/102 欄位差異 |
| 2026-11-26 | 完成 | 新增 /db 指令（up/down/status），底層 db/db.sh |
| 2026-11-26 | 完成 | 7b.2 trh_mock 建立，14 支 API、情境切換；flow 測試 20/20 |
| 2026-11-26 | 完成 | 新增 /mock 指令（serp_mock＋trh_mock 背景開關），底層 tools/mock.sh |
| 2026-11-26 | 調查 | netpages：框架設定用，repo 內為誤 commit 的 gitlink（空），需向同事索取 |
| 2026-11-26 | 完成 | run-local.sh、tools/conn_encrypt.sh、NuGet.Config；確認只缺兩個私有套件；.sln 參考 repo 外專案 |
| 2026-11-27 | 完成 | 私有套件 58 個（SHA-512 全數驗證）放入 _packages/；restore、build 成功（0 錯誤）；Security.Encrypt 確認可用，加密連線字串已寫入 .env.local |
| 2026-11-27 | 卡住 | 啟動時框架（AddInApiFramework）要讀 `{LayoutTempPath}/systemdomain.json`，檔案不存在即崩潰 → 需同事提供 netpages（至少 systemdomain.json） |
| 2026-11-30 | 完成 | 取得 netpages/systemdomain.json；主程式首次在本機啟動成功：health、swagger、SSO 登入（serp_mock）、DB 查詢、TRH105→trh_mock 全部通過 |
| 2026-11-30 | 完成 | 單元測試 62/62 通過；第 8 節全部完成，本機運行環境建置完成 |
| 2026-12-03 | 完成 | repo 新增 Redis 全域限流（StackExchange.Redis）與監控表 TrhThrottleMetricsHistory：run-local.sh 改指向本機 Homebrew Redis（db1、ENV=local）；新表以 db/patches 補建（依實體推導，非正式 DDL）；實測限流 key、監控寫入正常 |
