# CLAUDE.md

## 工作區

- 本目錄是 CENTCTRLAPI（台鐵假期中控 API）的本機開發工作區。`server_repo/` 是公司 repo；其餘檔案是本機輔助，以工作區自己的 git repo 與其他開發者共用，不進公司 repo。新電腦的建置步驟見 [ONBOARDING.md](ONBOARDING.md)。
- 只屬於某一台電腦或某一位使用者的規則與事實（機器環境、個人偏好、Railway 專案路徑）放在 `CLAUDE.local.md`，不進 repo。
- 指令與目錄說明見 [README.md](README.md)。
- [SETUP_LOCAL.md](SETUP_LOCAL.md)、[TEAM_REPORT.md](TEAM_REPORT.md) 是建置本機運行環境期間產生的紀錄（建置步驟／決策、建置中發現的 repo 問題），僅供參考，不是日常工作紀錄。

## 工作範圍

使用者的工作是設計重構的結構與策略，並在新結構下撰寫新的 API；非必要不修改舊程式。舊程式的問題（例如 `docs/RECHECK_20261203.md` 中的 C-xx、N-xx）是整理成回報交給團隊的資訊，不是這裡的待辦。前端用的 API 都已有 v2，接著是其他部門呼叫的 API，最後是排程與日報對帳；建議下一步時依這個順序（`docs/STRANGLER_PLAN.md` 第 5 節）。新程式要能與舊程式並存，共用底層設施時用組合的方式，不去改動舊程式。新結構的設計決策在 `docs/NEW_ARCHITECTURE.md`。

選擇做法時以最適合、最簡單、最有效率為準，團隊是否熟悉不列為考量。

舊版寫入的資料造成新版 API 回應與規格不符時（例如欄位為空字串或 null），不用理會，不列為建議、不詢問；只處理新程式本身的邏輯錯誤。

新程式（`server_repo/Centctrl.Api`）的每支 API 都要有規格檔 `server_repo/ApiSpec/<群組>/<API名稱>.md`，寫法依 `server_repo/ApiSpec/GUIDE.md`（這份是新規格，不屬於下方「repo 內的規範文件當作不存在」的範圍）。新增或修改 API 時，先改規格再改程式：同步更新規格檔的「最後修改」時間（到分鐘）、`ApiSpec/API_LIST.md` 的清單列、程式的請求類別與檢核屬性，最後用 `./test-local.sh` 跑全部測試；規格與程式、清單不一致時測試會失敗。

撰寫或修改新程式的註解時，依 `docs/NEW_ARCHITECTURE.md` D17。

使用者要取代某支舊 API 時，先讀 `docs/REPLACE_LEGACY_API.md`，照它進行。做排程或新 job 前，先讀 `docs/SCHEDULER_DESIGN.md`。

API 的呼叫端（前端 Railway 與其他部門系統）及各自的認證、欄位依據見 `docs/NEW_ARCHITECTURE.md` 0.2。要確認前端用到的端點或欄位時，讀 Railway 專案（路徑見 `CLAUDE.local.md`）`api/` 下最新的 `台鐵假期_API_*.xlsx` 的文字版 `EXTRACT.md`。Railway 專案只讀取作為參考，不修改。

## 操作規則

- 不要 `cd` 進子目錄：一律用絕對路徑，git 用 `git -C server_repo ...`（`cd` 會讓工作目錄跑掉）。
- dotnet 不在預設 PATH：指令前設 `DOTNET_ROOT=$HOME/.dotnet PATH=$HOME/.dotnet:$PATH`。
- 對 `.csproj` 操作，不對 `.sln`：`.sln` 參考了 repo 外的專案，restore／build 會失敗。
- 需要查本機 DB 佐證而 DB 沒開時，直接執行 `/db up` 開啟，不必停下來詢問。
- 用完就關：筆電記憶體少，DB 與 mock 用完執行 `/db down`、`/mock down`（使用者還在用時除外）。
- 啟動主程式用 `./run-local.sh`；本機設定覆寫都放在這支腳本，不改 repo 的 appsettings。

## 公司 repo（server_repo）

- 未經使用者要求，不修改、不 commit、不 push。
- 修改 repo 程式碼前：若目前分支不是 `feature/*`，先建立新分支 `feature/yyyyMMdd_簡述`（比照既有命名，如 `feature/20261112_調整需求單訂單邏輯`）。從最新的 `master` 切出；`master` 還沒有 `Centctrl.Api` 時，新程式的工作從哪個分支切出先向使用者確認。不把 `testing` 或從 `testing` 切出的分支 merge 進 feature。
- 本機用的檔案、機密不放進 repo。
- repo 內的規範文件（`LionTech.InAPI.CENTCTRLAPI/docs/`、`.github/`）一律當作不存在，不讀、不引用、不作為判斷依據（含 `docs/reference/TRH_DB_Schema.md`，已證實欄位長度與實際 DB 不符）。這些文件是舊程式用的，含過期或錯誤的資訊，所以重構時當作不存在。「當作不存在」是指不讀、不引用，不代表 repo 沒有這類內容，不可據此說 repo「沒有」某種文件。事實只以實際程式碼與本機 DB 為準，有疑義先問使用者。盤點紀錄留在 [docs/archive/REPO_DOCS_AUDIT.md](docs/archive/REPO_DOCS_AUDIT.md) 僅供歷史參考。
- 委派 subagent 時，在指示中明確寫上這條規則。

## 機密與個資

- 不在對話或輸出中印出 `.env.local`、`trh_mock/keys/local_private.pem`、設定檔中的密碼／webhook。必須查看時先遮罩，並確認遮罩真的生效。
- `db/dump/` 含旅客、訂單資料：不外傳、不引用內容。
- 寫給團隊或外部的文件只標位置，不寫機密實際值。

## 環境事實

- 外部相依一律用本機替代（設定在 `tools/local-env.sh`）：DB 用 Docker 的 SQL Server、SERP 與台鐵 TRH 用 mock、Redis 用本機服務、Teams 通知關閉、SFTP 指向不存在的埠。連得到公司網路的電腦也一樣不直連。
- 本機 port：主程式 6704、serp_mock 6705、trh_mock 6706、SQL Server 1433（DB `Centctrl`）、Redis 6379（Homebrew 常駐服務，可能與其他專案共用；本專案用 database 1，不要停掉或清空其他 database）。
- trh_mock 以 `docs/trh_spec/` 的台鐵規格為準；規格更新時重跑 `docs/trh_spec/extract_spec.py`。
- 本機 DB 的結構或資料要變動時（收到新的測試站 dump、repo 新增資料表卻沒附建表 SQL、新程式要加表或索引），或要產生交給 DBA 的合併腳本時，先讀 [db/DB_GUIDE.md](db/DB_GUIDE.md)。

## 回覆

- 使用繁體中文。
