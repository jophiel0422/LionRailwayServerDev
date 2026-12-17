# 交接：在自己的 Mac 建置 CENTCTRLAPI 開發環境

這個工作區讓 CENTCTRLAPI（台鐵假期中控 API）可以完全在本機執行：資料庫用 Docker 的 SQL Server，SERP 登入和台鐵 TRH API 用本機的假服務（mock），Teams 通知關閉、SFTP 上傳指向不存在的本機埠。這些覆寫都在 `tools/local-env.sh`，即使連得到公司網路，訂票、退票等操作也不會送到台鐵測試站。

工作區由兩個 repo 組成：

| 位置 | 內容 | 來源 |
|------|------|------|
| `railway_server/`（本 repo） | 啟動與測試腳本、DB 腳本、mock、文件、Claude Code 設定 | GitHub 私有 repo |
| `railway_server/server_repo/` | CENTCTRLAPI 程式碼（公司 repo） | 公司 Azure DevOps |

機密和個資都不在 git 裡：`.env.local`（DB 密碼）、`trh_mock/keys/`（mock 金鑰）由 `bootstrap.sh` 在你的電腦上產生；`db/dump/`（測試站資料）要另外取得。

---

## 第 1 步：安裝工具

```bash
# Docker Desktop（SQL Server 跑在容器裡）
brew install --cask docker
```

裝好後打開 Docker Desktop 一次。Apple Silicon 的 Mac 要在 Settings → General 勾選「Use Rosetta for x86_64/amd64 emulation」，因為 SQL Server 映像只有 amd64 版。

```bash
# .NET 10 SDK：用微軟的安裝腳本裝到 ~/.dotnet（Homebrew 的 dotnet-sdk 是 11.0，不能跑 net10 專案）
curl -fsSL https://dot.net/v1/dotnet-install.sh | bash -s -- --channel 10.0 --install-dir "$HOME/.dotnet"
```

```bash
# 讓新開的終端機找得到 dotnet
echo 'export DOTNET_ROOT="$HOME/.dotnet"' >> ~/.zprofile
echo 'export PATH="$DOTNET_ROOT:$DOTNET_ROOT/tools:$PATH"' >> ~/.zprofile
```

```bash
# Redis（台鐵 API 限流用；本專案使用 database 1）
brew install redis
brew services start redis
```

開一個新的終端機，`dotnet --list-sdks` 要出現 `10.0.x`。

## 第 2 步：取得工作區

```bash
git clone https://github.com/jophiel0422/LionRailwayServerDev.git railway_server
```

## 第 3 步：把公司 repo clone 到 `server_repo/`

```bash
git clone <公司 Azure DevOps 的 CENTCTRLAPI repo 網址> railway_server/server_repo
```

`server_repo/` 已經列在工作區的 `.gitignore`，兩個 repo 不會互相影響。

## 第 4 步：放入測試站 dump

把下列三個檔案放到 `db/dump/`，檔名要完全一樣：

| 檔名 | 內容 |
|------|------|
| `CentralAPI_DB.sql` | 表結構與索引 |
| `CentralAPI_DB_DATA.sql` | 資料（不含 Order） |
| `CentralAPI_DB_DATA_Order.sql` | Order 資料 |

這些檔案含旅客和訂單個資，放好後執行 `chmod 600 db/dump/*.sql`，不要傳到其他地方。

## 第 5 步：執行 bootstrap

```bash
cd railway_server
./bootstrap.sh
```

它會依序做這些事，可以重複執行，做過的步驟會略過：

1. 檢查工具、`server_repo`、`db/dump` 是否就緒，缺什麼會告訴你
2. 產生 `.env.local`（隨機的 sa 密碼）和 trh_mock 金鑰
3. 開啟 Docker 與 SQL Server，第一次會載入 dump（約數分鐘）
4. 還原 NuGet 套件（`LionTech.*` 私有套件從公司套件庫下載）、產生主程式用的加密連線字串
5. 最後檢查，全部 ✓ 就完成

## 第 6 步：設定 Claude Code（有用 Claude Code 才需要）

```bash
cp CLAUDE.local.md.example CLAUDE.local.md
```

把裡面的 Railway 前端專案路徑改成你電腦上的位置。`CLAUDE.md` 是共用的工作規則，`CLAUDE.local.md` 只放你這台電腦的事實和個人偏好，不會進 repo。

---

## 日常使用

| 做什麼 | 終端機 | Claude Code |
|--------|--------|-------------|
| 啟動主程式（會自動開 DB 與 mock） | `./run-local.sh` | |
| 只檢查環境 | `./run-local.sh --check` | |
| 跑全部測試 | `./test-local.sh` | |
| 開／關 DB | `./db/db.sh up`／`./db/db.sh down` | `/db up`／`/db down` |
| 開／關 mock | `./tools/mock.sh up`／`./tools/mock.sh down` | `/mock up`／`/mock down` |
| 測試稽核 | `./tools/test-audit.sh` | `/test-audit` |
| 用新的 dump 重建 DB | `./db/load-dump.sh --yes` | |

主程式啟動後：

- Swagger：http://127.0.0.1:6704/api/swagger
- 登入（serp_mock 會直接放行）：http://127.0.0.1:6704/api/Common/SerpSingleSignOn?userId=007257&systemId=CENTCTRLAP&sessionId=local
- 其他使用者帳號在 `serp_mock/users.json`

SQL Server 容器最多使用 2.5 GB 記憶體，用完執行 `./db/db.sh down`，會一併關閉 Docker Desktop。

| 服務 | 位址 |
|------|------|
| CENTCTRLAPI | http://127.0.0.1:6704 |
| serp_mock | http://127.0.0.1:6705 |
| trh_mock | http://127.0.0.1:6706 |
| SQL Server | `127.0.0.1,1433`，DB `Centctrl`，帳號 `sa`，密碼在 `.env.local` |
| Redis | `127.0.0.1:6379`，database 1 |

## 開發規則

- 新程式寫在 `server_repo/Centctrl.Api`，舊程式 `LionTech.InAPI.CENTCTRLAPI` 非必要不改。設計方針與決策在 `docs/NEW_ARCHITECTURE.md`。
- 每支新 API 先寫規格 `server_repo/ApiSpec/<群組>/<API名稱>.md`（寫法見 `server_repo/ApiSpec/GUIDE.md`），再寫程式；規格、`ApiSpec/API_LIST.md` 和程式不一致時測試會失敗。
- 改公司 repo 前先開分支 `feature/yyyyMMdd_簡述`。
- 對 `.csproj` 執行 dotnet 指令，不要對 `.sln`：`.sln` 參考了 repo 外的專案，會失敗。
- 本機設定一律寫在 `tools/local-env.sh`（環境變數覆寫），不改 repo 的 appsettings。
- DB 結構有變動（新表、新索引、收到新 dump）時先讀 `db/DB_GUIDE.md`。
- `server_repo` 裡的 `LionTech.InAPI.CENTCTRLAPI/docs/`、`.github/` 是舊程式的文件，含過期或錯誤的內容，不作為依據；事實以程式碼與本機 DB 為準。

工作區本身（腳本、文件、mock）有改動時，在 `railway_server/` 正常 commit、push，另一方 `git pull` 就會同步。

## 遇到問題

| 狀況 | 處理 |
|------|------|
| 還原套件時找不到 `LionTech.*` | 連不到公司套件庫。確認公司網路與 NuGet 來源設定；或向同事拿 `.nupkg` 放進 `_packages/`（工作區的 `NuGet.Config` 會從那裡找） |
| SQL Server 容器起不來 | 確認 Docker Desktop 已開啟、Rosetta 選項已勾選；`docker logs centctrl-mssql` 看原因 |
| `./run-local.sh --check` 的 Redis 打叉 | `brew services start redis` |
| 主程式回 500、log 說缺欄位或缺資料表 | 執行 `./db/apply-patches.sh` 套用最新的 DB 腳本 |
| port 被占用 | `lsof -i :6704`（或 6705、6706、1433）找出占用的程式 |

主程式的 log 在 `_data/fileroot/`，mock 的 log 在 `_logs/`。
