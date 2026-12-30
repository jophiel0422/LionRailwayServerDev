# railway_server 本機開發工作區

CENTCTRLAPI（台鐵假期中控 API）在 Mac 本機運行所需的一切。程式碼在 `server_repo/`（公司 repo，各自從 Azure DevOps clone），其餘是本機輔助，以本工作區自己的 git repo 共用，**不進公司 repo**。

- 新電腦建置：[ONBOARDING.md](ONBOARDING.md)（`./bootstrap.sh` 一次完成）
- 最初在離線開發機建置的紀錄：[SETUP_LOCAL.md](SETUP_LOCAL.md)
- 待回報團隊事項：[TEAM_REPORT.md](TEAM_REPORT.md)

## 常用指令

在 Claude Code 對話中用斜線指令；終端機可直接跑右欄腳本。

| 指令 | 終端機 | 作用 |
|------|--------|------|
| `/db` 或 `/db up` | `./db/db.sh up` | 開啟本機 SQL Server（Docker 未開會自動開） |
| `/db down` | `./db/db.sh down` | 關閉 DB 與 Docker Desktop，釋放記憶體 |
| `/db status` | `./db/db.sh status` | DB 狀態 |
| `/mock` 或 `/mock up` | `./tools/mock.sh up` | 背景啟動 serp_mock＋trh_mock |
| `/mock down` | `./tools/mock.sh down` | 關閉假服務 |
| `/mock status` | `./tools/mock.sh status` | 假服務狀態 |
| `/mock logs` | `./tools/mock.sh logs` | 最近 log |

`/mock` 系列可加 `serp` 或 `trh` 只操作其一，例如 `/mock down trh`。

`/test-audit` 檢查測試本身靠不靠得住：跑全部測試並產生逐筆結果與涵蓋率（`./tools/test-audit.sh`，結果在 `_test-audit/latest/`），再故意改壞幾處程式確認測試會失敗，最後列出漏測。做完一支新 API、改了共用元件、或交給團隊前使用。

啟動主程式：

```bash
./run-local.sh
```
檢查環境 → 開 DB 與 mock → 以本機設定啟動（`--check` 只檢查不啟動、`--no-deps` 不自動開 DB／mock）

新程式的全部測試（會先套用 DB 腳本並重建測試資料庫）：

```bash
./test-local.sh
```

舊程式的單元測試（Tests 專案不在 .sln 內，需直接指定）：

```bash
dotnet test server_repo/LionTech.InAPI.CENTCTRLAPI.Tests/LionTech.InAPI.CENTCTRLAPI.Tests.csproj
```

其他：

```bash
./db/load-dump.sh --yes
```
以測試站 dump 重建本機 DB（約 2 分鐘，會覆蓋本機資料）

```bash
dotnet run trh_mock/test/flow.cs
```
trh_mock 端對端測試（需先 `/mock up`）

## 本機服務

| 服務 | 位址 | 取代 |
|------|------|------|
| SQL Server 2022（Docker） | `127.0.0.1,1433`，DB `Centctrl`，帳號 `sa` | 公司測試站 DB |
| Redis 7（Homebrew 常駐服務） | `127.0.0.1:6379`，database 1，key 字首 `trh:rl:local:` | 測試區 K8s Redis（台鐵 API 限流與監控） |
| serp_mock | `http://127.0.0.1:6705` | SERP SSO 驗證 |
| trh_mock | `http://127.0.0.1:6706` | 台鐵 TRH API |
| CENTCTRLAPI | `http://127.0.0.1:6704`（Swagger：`/api/swagger`） | — |

## 目錄

| 路徑 | 內容 |
|------|------|
| `server_repo/` | 公司 repo（`git -C server_repo ...` 操作） |
| `CLAUDE.md` | Claude Code 共用工作規則（新 session 自動載入）；個人與本機的部分放 `CLAUDE.local.md`（不進 repo，範本 `CLAUDE.local.md.example`） |
| `bootstrap.sh` | 新電腦第一次建置（檢查工具、產生機密、載入 dump、還原套件），可重複執行 |
| `ONBOARDING.md` | 新電腦建置與日常使用說明 |
| `SETUP_LOCAL.md` | 運行清單、決策紀錄、進度 |
| `TEAM_REPORT.md` | 待回報團隊的問題與待索取項目 |
| `db/` | DB 開關與匯入腳本；`db/patches/` 為 repo 新增但 dump 沒有的資料表（`./db/apply-patches.sh` 套用，也會套用 repo 的 `Centctrl.Api/Database/` 腳本）；`./db/test-db.sh` 重建測試專用的 `CentctrlTest`（只有結構，`./test-local.sh` 會自動執行）；`db/release/` 為交給 DBA 的合併腳本；`db/dump/` 為測試站 dump（含個資，勿外傳）。結構或資料要變動時見 [DB_GUIDE.md](db/DB_GUIDE.md) |
| `serp_mock/` | SERP 假服務（[README](serp_mock/README.md)） |
| `trh_mock/` | 台鐵 API 假服務（[README](trh_mock/README.md)） |
| `docs/RECHECK_20261203.md` | 依新版程式（bf36f18）複核既有問題的結果、新發現的問題與更新後的優先順序；逐項明細在 `docs/recheck_20261203/` |
| `docs/archive/` | 已被取代或已完成的文件（第一、二次審查、審查比對、模型比較、核對紀錄、急修說明、repo 規範文件盤點、權限的前端規劃、最早兩支 API 的新舊比較），僅供歷史參考 |
| `server_repo/ApiSpec/` | API 規格。清單見 `API_LIST.md`、寫法見 `GUIDE.md`、共用定義在 `common/`、各 API 依群組分資料夾。在公司 repo 內 |
| `docs/NEW_ARCHITECTURE.md` | 新結構設計決策：方針、沿用與不沿用的既有元件、各項決策、新增一支 API 的步驟、待決定事項 |
| `docs/REPLACE_LEGACY_API.md` | 取代一支舊 API 的順序與規則 |
| `docs/SCHEDULER_DESIGN.md` | 新 job 的排程設計（未實作） |
| `docs/FRAMEWORK_BASIC_AUTH.md` | 公司框架 Basic 驗證的調查，決定其他部門端點的驗證方式時參考 |
| `docs/FRONTEND_API_STATUS.md` | 前端 API 的 v2 對照、規格修改時間與前端是否跟上 |
| `docs/LEGACY_SQL_REVIEW.md` | 逐支舊 API 的 SQL 與競態檢查紀錄 |
| `docs/PERMISSION_PLAN.md`、`docs/PERMISSION_QA.md` | 權限模型與管理規則、QA 測試說明 |
| `docs/QUESTIONS_FOR_PREV_ENGINEER.md` | 待詢問前任後端工程師的問題與答案 |
| `docs/V2_IMPROVEMENTS.md` | v2 相對於舊版修正的問題與補上的項目（輸入檢核、權限、重複送出、台鐵呼叫、正確性、效能），以及還沒涵蓋的部分 |
| `docs/STRANGLER_PLAN.md` | 架構替換規劃（現況盤點、替換分組與順序） |
| `docs/OPTIMIZATION_BACKLOG.md` | 檢查 repo 時記下的優化建議（未排入、未改 repo） |
| `docs/CODE_REVIEW_ISSUES_20261127.md` | 程式審查問題清單（92 項，依嚴重度排列，含修正順序與架構改善方向）。**交付與追蹤修正以這份為準** |
| `docs/DB_DESIGN_AUDIT_20261202.md` | 資料表設計盤點：問題、影響、在現有表範圍內的優化作法與處理順序（重構重新設計資料表的基礎） |
| `docs/PACKAGE_SECURITY.md` | 公司共用套件（`LionTech.*`）造成的資安問題：log 記錄登入 cookie、Basic／IP 可偽造、連線字串 DES 加密、套件已知弱點，供回報團隊 |
| `docs/trh_spec/` | 台鐵官方規格與 mock 用精簡版（[README](docs/trh_spec/README.md)） |
| `run-local.sh` | 本機啟動主程式（所有本機設定覆寫都在這裡） |
| `NuGet.Config` | 套件來源：nuget.org ＋ `_packages/`（私有套件） |
| `_packages/` | 私有套件 `.nupkg` |
| `_data/fileroot/` | 主程式 log 與上傳檔根目錄 |
| `netpages/` | `LayoutTempPath`：`systemdomain.json`（框架啟動必讀的系統代碼→網域對照） |
| `tools/` | `mock.sh`、`test-audit.sh`＋`test_audit_report.py`（`/test-audit` 的自動部分）、`conn_encrypt.sh`（產生加密連線字串）、`trh_probe/`（直連台鐵 SIT 測試） |
| `.claude/commands/` | `/db`、`/mock`、`/test-audit` 指令定義 |
| `_logs/` | 假服務 log |
| `_test-audit/` | `/test-audit` 的結果（`latest/` 每次覆蓋） |

## 機密檔案（勿外傳、勿提交）

- `.env.local`：本機 SQL Server `sa` 密碼
- `trh_mock/keys/local_private.pem`：mock 自產私鑰（只影響本機）
- `db/dump/`：測試站資料，含旅客／訂單資料
