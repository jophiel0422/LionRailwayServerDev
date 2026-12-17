# 優化建議清單

檢查 `server_repo` 時記下、之後再處理的優化建議。只是建議，尚未排入、未修改 repo。

2026-12-03 已依 `testing` 分支 `bf36f18` 複核，各項現況已更新；核對明細見 [RECHECK_20261203.md](RECHECK_20261203.md) 與 [recheck_20261203/recheck_plans.md](recheck_20261203/recheck_plans.md) 第 2 節。

---

## OPT-001 必經前置檢查集中宣告（filter / pipeline）

- 記錄日期：2026-11-26
- 來源：與 INSTO.Tap/api 的架構比較
- 狀態：待評估

### 現況

權限、歸屬等每支 API 都要跑的前置檢查，散寫在各個 Service 裡，各寫各的：

- 同組（team）檢查：`Application/Services/Request/CancelRequestService.cs`、`CreateRequestService.cs`（比對 `applicantTeamId` 與 `ICurrentUser.UserTeamId`）
- 對外呼叫端權限：`Application/Services/Tickets/GetETicket/GetETicketService.cs`（`IExternalCallerAuthPolicy`）
- 排程手動觸發權限：`Application/Services/Schedule/ExecuteJobService.cs`（`IJobAuthPolicy`）
- 免驗證的白名單另外放在 `Common/Auth/TrhAllowAnonymousConvention.cs` 與 appsettings `Auth:AnonymousControllers`
- 2026-12-03（bf36f18）：匿名判定有三種來源：控制器名稱規則（等於 `Test`、以 `TRH` 開頭，`TrhAllowAnonymousConvention.cs:52-62`）、設定清單、方法上的 `[AllowAnonymous]`。新增的匿名端點都是逐一在方法上加 attribute（`api/Watch/TrhThrottle/*` 4 支、`api/test/mock/*` 10 支）。同屬測試控制器的 `MockIntegrationTestController` 靠方法 attribute 匿名，`TeamsNotificationTestController` 則要登入，名稱規則對兩者都不適用。

問題：新增 API 時容易漏寫檢查；從 Controller 看不出這支 API 套了哪些檢查；同一種檢查各處寫法可能不一致。

### 參考：Tap 的做法

Tap 的每個 endpoint 都繼承 `AppBase`，用 `$check` 宣告輸入規則，`__invoke` 會固定依序執行：
解析 JSON → 驗證輸入 → API 金鑰／帳號狀態 → IP 白名單 → HMAC 簽章 → 時間戳，全部通過才進 `action()`。
每支 API 都會跑同一套檢查，不必每次自己呼叫。

（根類別固定流程的做法本身可行；Railway 可用 ASP.NET 的 filter 達到相同效果，見 OPT-002。）

### 建議方向（擇一或並用）

1. **Attribute + Filter**：例如 `[RequireSameTeam]`、`[ExternalCaller]`，由 `IAsyncActionFilter` 或 `IAuthorizationFilter` 執行；從 Controller 上就能看出套了哪些檢查。
2. **ASP.NET Core Authorization Policy / Requirement**：把歸屬檢查寫成 resource-based authorization（`IAuthorizationHandler<TRequirement, TResource>`）。
3. **Service pipeline / decorator**：用 Scrutor `Decorate` 包住 Service，在進入商業邏輯前統一驗證。

### 注意

- 歸屬檢查需要先查 DB 取得資源（例如需求單）。放進 filter 後可能多查一次，或必須把查到的資源傳給 Service，要先決定資料怎麼往下傳。
- 先盤點所有檢查點再動手；改之前依 CLAUDE.md 規則建立 `feature/*` 分支。

---

## OPT-002 降低新增一支 API 的成本（減少樣板）

- 記錄日期：2026-11-26
- 來源：與 INSTO.Tap/api 的架構比較
- 狀態：待評估
- 相關：OPT-001（同一個根源：成本高 → 複製貼上 → 漏檢查、寫法分歧）

### 現況

- 新增一支台鐵 API（以 TRH004 為例）要動 9 個檔：
  - `Controllers/TRH004/TRH004Controller.cs`
  - `Application/Services/TRH004/TRH004Service.cs`、`Application/Interfaces/Services/TRH004/ITRH004Service.cs`
  - `DTOs/TRH004/TRH004Request.cs`、`TRH004Response.cs`
  - `Infrastructure/HttpClients/TRH004/Client/TRH004Api.cs`、`Application/Interfaces/HttpClients/TRH004/ITRH004Api.cs`
  - `Infrastructure/HttpClients/TRH004/Input/TRH004InputModel.cs`、`Output/TRH004OutputModel.cs`
  - 另外要在 `Infrastructure/DependencyInjection.cs` 加一段 `AddTrhHttpClient` 註冊。
- 新增一支內部 API（以 CancelRequest 為例）要 5 個檔：Controller action、Service 與介面、Request／Response DTO；需要查 DB 的話，再加 Repository 與介面。
- 14 個 `TRHxxxApi` 是複製貼上的樣板：`TRH004Api.cs` 和 `TRH005Api.cs` 把編號換掉後比對，只差方法名稱、註解與台鐵端路徑字串。
- 大多數介面只有一個實作。

### 影響

- 開發時間花在搬樣板。
- 大家複製最近的一支來改，寫法逐漸分歧。
- 共用行為（重試、記錄 API 呼叫、逾時）要調整時，得改 14 處。

### 參考：Tap 的做法

一支 endpoint 就是一個繼承 `AppBase` 的類別，宣告 `$check` 加上實作 `action()`，再到 route 檔加一行。
成本低的原因是根類別採用 Template Method：`__invoke` 固定執行前置流程，子類別只寫業務邏輯；回應格式、例外處理只寫一次。這是正常、有效的架構設計，值得參考。
要注意的是根類別的內容：`AppBase` 同時放了特定功能的錯誤訊息（`abs_error`）、以字串 key 取用所有服務、加解密等。原則是根類別只放「每一支 API 都需要」的東西。
套用到 Railway：前置流程用 ASP.NET 內建的 filter／middleware 管線；共用回應工具、少量 helper 可以放在自訂的 `ApiControllerBase`；台鐵電文的共用部分用共用 client（見下方建議 1）。

### 建議方向

1. **共用台鐵 client**：用一個 `ITrhClient.SendAsync<TIn, TOut>(transCode, input, logContext)` 取代 14 個 `TRHxxxApi`／`ITRHxxxApi`。逾時、重試參數依 transCode 放設定或對照表。新增一支台鐵 API 時，只要寫 Input／Output 兩個模型。
2. **拿掉 1:1 介面**：只有一個實作、也沒有替換需求的 Service 介面可以拿掉，只在外部 API、DB 等需要替換（測試要 mock）的地方保留。
3. **前置檢查用宣告的方式**：見 OPT-001。
4. 目標：新增一支台鐵 API 從 9 個檔降到約 3 個（DTO 加 Controller 的 action）。

### 注意

- TRH002 的重試策略和其他 API 不同（另列問題：沒處理 S10120），共用 client 要支援依 transCode 個別設定。
- 拿掉介面會影響現有測試的 mock（`LionTech.InAPI.CENTCTRLAPI.Tests`），要一起調整。
- 可以分批遷移：先做共用 client，新的 API 改用它，舊的逐步換掉。

---

## OPT-003 單號產生規則只留一份

- 記錄日期：2026-11-26
- 來源：全面程式檢查 B15（見 [archive/CODE_REVIEW_20261126.md](archive/CODE_REVIEW_20261126.md)）
- 狀態：待評估

### 現況

`Request.reqOrdrNo`、`Order.bookOrdrNo` 的產生規則寫了兩份：DB 欄位預設值一份，`RequestRepository.cs:97`、`OrderRepository.cs:35` 的 SQL 一份。程式都明確帶單號寫入，所以 DB 預設值從來沒被用到。

2026-12-03（bf36f18）：程式版已改為 `VARCHAR(10)`（B15 已修，commit db8e0c7／72e8e61），單號不再溢位；末 5 碼仍以 `RIGHT(...,5)` 截位、超過 99,999 後循環，唯一性靠日期前綴。兩份規則並存的問題沒有變。

### 建議

1. **只讓 DB 預設值產生單號**：INSERT 不帶單號，改用 `OUTPUT INSERTED.reqOrdrNo`／`INSERTED.bookOrdrNo` 取回；刪掉程式裡自己組單號的那段。呼叫端自帶單號的行為要保留。
2. **是否每日重置是需求決定，不是必要**：
   - 目前序號是全域遞增，DB 不會每天歸零。
   - 超過 99,999 後取末 5 碼，會從 `00000` 重新開始；因為帶日期，同一天內累計超過 10 萬筆才會重號。
   - 台鐵規格與程式都沒有限制 `00000`，送台鐵的 `extOrderNo` 是 UUID，不是這個單號。
   - 只有業務要求「單號 = 當日流水號」時，才需要另外做計數表。

---

## OPT-004 輸入檢核集中在進入 Service 之前

- 記錄日期：2026-11-26
- 來源：全面程式檢查 V1、F4（見 [archive/CODE_REVIEW_20261126.md](archive/CODE_REVIEW_20261126.md)）
- 狀態：待評估
- 相關：OPT-001（前置檢查集中宣告）

### 現況

- 機制正常：所有 controller 都有 `[ApiController]`，DTO 檢核屬性不合格時自動回 400，`Common/ModelValidationSetup.cs` 統一回應格式。
- 規則覆蓋不完整：例如 `TicketNeed.tktCnt` 沒有範圍、乘車日字串沒有檢查格式、票種沒有檢查重複；報表、FileView、SFTP、退票確認、查餘座、WatchDog 等 request DTO 完全沒有檢核屬性。
- 規則分散：一部分寫在 DTO 屬性，一部分在 Service 手寫 if（例：`CreateRequestService.cs:131-213`），要兩邊都讀完才知道擋了什麼；Service 內的檢查晚於寫入時會留下殘資料（CreateTktOrder 的孤兒需求單）。

### 建議

1. **單一欄位的格式、範圍** → 一律寫成 DTO 屬性（`[Range]`、`[RegularExpression]`、日期改用 `DateOnly` 或加格式檢查）。
2. **跨欄位規則**（重複、總和、成對）→ DTO 實作 `IValidatableObject`，或每個 request 一個集中的 validator，在 model binding 階段一起回 400。
3. **Service 只保留需要查 DB 的業務規則**（狀態、歸屬、可訂窗口），並且放在任何寫入之前。

### 注意

- 先盤點每個 request DTO 實際需要的規則，以程式碼和台鐵規格（`docs/trh_spec/`）為準。
- 把 Service 內的 if 移到 DTO 時，錯誤代碼、訊息會從 Service 自訂的改成 400 的統一格式，要確認前端是否依賴原本的錯誤代碼。

---

## OPT-005 錯誤回應的 HTTP 狀態碼要反映「誰的錯」

- 記錄日期：2026-11-26
- 來源：全面程式檢查 F4、V1 的討論
- 狀態：待評估
- 相關：OPT-004（輸入檢核）

### 現況

- 錯誤種類與 HTTP 碼的對應在 `Common/ApiErrorCode.cs`：ValidationError 400/S4000、Forbidden 403/S4030、NotFound 404/S4040、BusinessError 422/B9000、TrhBusinessError 424/T99999、ServerError 500/S5000。業務細分靠 `subCode`（例：`RequestAlreadyCancelled`）。
- **呼叫端的錯被報成伺服器的錯**：沒在檢核階段擋下的輸入錯誤，會以未處理例外的形式抵達 `ApiExceptionMiddleware`，一律回 500／S5000「伺服器錯誤」，並寫一筆錯誤 log。已知例子：
  - 票種重複撞 PK（F4(a)）
  - `source` 非法值的 `Enum.Parse`（S9）
  - 日期格式錯誤的 `ParseExact`（F6）
  - `pageIndex=0` 導致 OFFSET 為負（F11）
- 2026-12-03（bf36f18）新增的限流監控端點寫法不一致：`TrhThrottle/Status`、`History` 失敗回 500，並把 `ex.Message` 放進回應（`Controllers/WatchDog/WatchServiceStatusController.cs:245,352`），這兩支是匿名端點；`ApiCallStats` 失敗回 200、msgCode `000000`、msgDesc「查詢失敗…」（`:419`）。
- **rCode 大類與 HTTP 碼一對一**：S4000↔400、S5000↔500 等，這一層資訊重複，真正有額外資訊的是 subCode。

### 影響

- 呼叫端看到 5xx 會當成暫時性錯誤重試（本專案自己呼叫台鐵的 Polly 也是這樣判斷），參數錯誤回 500 會造成無意義重試。
- 監控以 5xx 比例當健康指標時，會觸發假告警；真正的系統錯誤被淹沒在誤報裡。
- 正式環境的 500 只顯示通用訊息，前端無法告訴使用者要改什麼。

### 建議

1. **輸入錯誤一律在進入 Service 前擋下並回 400**（見 OPT-004）；Service 內預期得到的業務錯誤，用 `ApiException` 明確指定種類，不要讓 .NET／DB 的例外直接冒出去。
2. **分工原則**：HTTP 碼告訴機器「誰的錯、能不能重試」，rCode／subCode 告訴業務程式「具體是哪一種錯」。rCode 大類是否保留，要先確認前端是否依賴；不急著拿掉，但新增錯誤時以 subCode 細分即可。

### 注意

- 調整後原本回 500 的情況會改回 4xx，前端的錯誤處理（例如依 HTTP 碼決定顯示或重試）要一起確認。

## OPT-006 移除啟動程式中重複與空的註冊

來源：[CODE_REVIEW_ISSUES_20261127.md](CODE_REVIEW_ISSUES_20261127.md) 原 L-04，因沒有實際後果移到這裡。

### 現況

行號已依 bf36f18 更新。

- Teams 通知元件以相同寫法註冊了兩次（`Program.cs:119,122`）；兩次內容相同，系統取最後一次，執行結果沒有差別。
- `Program.cs:86` 呼叫了無參數的 `AddInfrastructure()`，方法本體是空的（`Infrastructure/DependencyInjection.cs:45-48`）；真正的註冊在 `Program.cs:179` 帶設定檔參數的那一次。

### 建議

刪掉重複的註冊與空的初始化呼叫及空方法，避免日後修改時誤以為兩次註冊各有用途。

## OPT-007 資料表結構變更納入 repo（版本化遷移）

- 記錄日期：2026-11-30
- 來源：B15 修正方式（同事直接調整 sequence）與 Strangler Fig 規劃的討論
- 狀態：待評估
- 相關：OPT-003（單號規則）、[STRANGLER_PLAN.md](STRANGLER_PLAN.md) Phase 0「DB 變更」

### 現況

- repo 內沒有建表、改表的 DDL，各環境的資料表結構只存在 DB 本身。
- 結構變更直接在 DB 上手動執行，沒有紀錄。例：B15 的修正是直接把 `seq_Order` 改為 MINVALUE 1、MAXVALUE 99999、CYCLE；本機 DB 仍是預設設定，其他環境是否一致無從確認。
- repo 內的 schema 文件已證實欄位長度與實際 DB 不符，不能作為依據。

### 影響

- 程式與資料表結構可能不一致，部署新版時無法確認目標環境的結構是否就緒。
- 出問題時查不到結構是誰、何時、為何改的。
- 測試用的 DB 只能從 dump 還原，無法從空 DB 建出乾淨的結構。

### 建議

1. 建立基準：從正式區匯出目前的 schema 存成 `0000_baseline.sql`，各環境比對差異並對齊。
2. 之後每次變更寫成一支有編號的新腳本（例：`0001_seq_Order_cycle.sql`），和使用它的程式碼放在同一個 PR 一起 review。
3. 用 DbUp 依序套用腳本，DB 內的紀錄表記下已執行的腳本；在部署流程中自動執行（見下方「正式站的執行方式與權限」）。專案用 Dapper，EF Core migration 需要 EF 模型，不適用。
4. CI 與本機測試從空 DB 跑完所有腳本再跑測試，順便驗證腳本。

### 規則

- 只往前：已套用的腳本不再修改，修正一律寫新腳本。
- 正式 DB 不手動改 DDL，權限上就擋住；緊急修正事後也要補成腳本。
- 相容性變更：先加新欄位或新表，程式不再使用舊的之後，下一次發版才刪除。Strangler Fig 期間新舊程式並存，特別需要這條。
- 代碼表（如 `TRHErrorCode`）的資料也用腳本維護；外部匯入的資料（`train_fare`、`opagm20`）不放進遷移，但要寫明來源與匯入方式。

### 注意

- 主要成本在第一次建立基準與對齊各環境，需要能讀取正式區 schema 的人協助。
- B15 的 sequence 調整可當作第一支腳本；`seq_Request` 是否要同樣調整，要在這時一併確認。

### 正式站的執行方式與權限

2026-12-03 確認：正式區的結構變更由提交單子附上 SQL，交 DBA 執行。新程式的做法見 [NEW_ARCHITECTURE.md](NEW_ARCHITECTURE.md) D14（腳本進 repo、依序編號、可重複執行，不引入 DbUp）。以下為確認前的分析，保留作為參考。

- 遷移在部署流程中獨立一步執行：先跑遷移，成功才部署新版程式；失敗就停止，舊版繼續運行。若是 Kubernetes，可做成部署前的 Job 或 init container。
- 不在程式啟動時執行：那樣程式帳號就需要改表權限，被攻破時影響範圍變大；多台主機同時啟動也可能同時執行同一支腳本，DbUp 本身不處理。
- 帳號分開：
  - 遷移帳號：`db_ddladmin`，加上 `SchemaVersions` 紀錄表的讀寫權限。不用 `sa` 或 `db_owner`。
  - 程式帳號：只有資料讀寫（`SELECT`、`INSERT`、`UPDATE`、`DELETE`），不給改表權限。
  - 遷移帳號的帳密放在部署工具的機密儲存（例如 Azure DevOps secret variable、Key Vault），只有部署流程讀得到，不進 repo 或設定檔。
- 正式站目前各帳號的實際權限未知，要問 DBA 或維運。
- 權限不足，或規定只有 DBA 能改正式站結構時：
  - 部署前用 DbUp 的 `GetScriptsToExecute()` 列出待執行的腳本，或直接從 repo 取出新增的腳本檔。
  - 交給 DBA 在正式站執行，每支腳本最後寫入 `SchemaVersions` 標記為已執行。
  - 其他環境（測試、本機、CI）照樣由 DbUp 自動執行。
  - 只要所有變更都有腳本在 repo、每個環境都有紀錄表、沒有人跳過腳本直接改 DB，由 DBA 手動執行也能達到目的。

## OPT-008 追蹤編號串起整條處理流程

- 記錄日期：2026-12-01
- 來源：Strangler Fig 規劃的檢討（切換後比對、問題追查）
- 狀態：待評估
- 相關：[STRANGLER_PLAN.md](STRANGLER_PLAN.md) 第 6.4 節

### 現況

- 只有錯誤處理（`Common/ApiExceptionMiddleware.cs`、`Common/ModelValidationSetup.cs`）會輸出 `TraceIdentifier`。
- 建單後由佇列觸發 `Booking` job，job 再送台鐵電文並寫 `ApiCallLog`；這幾段之間沒有共同的編號，無法從一筆請求追到它造成的 job 執行與電文。
- 2026-12-03（bf36f18）未改善。新增的限流監控把 `ApiCallLog` 當作「真實呼叫次數」的來源，但一個邏輯呼叫只寫一筆、不含重試（見 OPT-014）。

### 影響

- 出問題時只能用時間與單號人工拼湊。
- 新舊實作切換後要比對行為差異時，無法以請求為單位串起完整過程。

### 建議

- 請求進入時產生或沿用呼叫端帶來的追蹤編號，寫入每一筆 log、`JobRunLog`、`ApiCallLog`。
- 寫入觸發佇列時把編號一起帶過去，job 執行時沿用。
- 回應標頭帶回編號，前端或外部系統回報問題時可以直接提供。
- 優先用 .NET 內建的 `Activity`（W3C Trace Context），之後要接 OpenTelemetry 不用改寫。

## OPT-009 會改變狀態的請求要能防止重複送出（冪等）

- 記錄日期：2026-12-01
- 來源：Strangler Fig 規劃的檢討
- 狀態：待評估
- 相關：B7、B8、S5

### 現況

- 建單（InApi `CreateTktOrder`、前端 `CreateRequest`）沒有判斷「同一請求是否已處理過」的機制，重送就會再建一張。
- 確認（`ConfirmTktOrder`）靠單據狀態檢查擋重複，但沒有防止並發的鎖，兩個請求同時進來仍可能都通過（B8）。

### 影響

- 可能重複建立需求單、重複向台鐵保留座位或確認。
- 呼叫端無法安全地重試，只能人工查詢後再決定。

### 建議

- 會改變狀態的請求要求呼叫端帶唯一鍵（例如 `Idempotency-Key` 標頭，或外部系統自己的單號）。
- 第一次處理時把唯一鍵與結果存下；收到相同唯一鍵時直接回傳先前的結果，不重複執行。
- 唯一鍵在 DB 加唯一索引，同時送達的兩個請求也只有一個能成立。

### 注意

- 要和呼叫端協調改送唯一鍵；呼叫端未改之前，可先用業務欄位組合判斷重複。

## OPT-010 交易邊界的統一規則

- 記錄日期：2026-12-01
- 來源：Strangler Fig 規劃的檢討
- 狀態：待評估
- 相關：B1～B3、B7～B10、B13、B14

### 現況

- 各 Service 自行決定交易範圍，有的先 commit 再呼叫台鐵（B7），有的逐張呼叫沒有交易（B9、B10），有的在 commit 前就快取結果（B14）。
- `TransactionExecutor` 的回滾例外會蓋掉原始例外（B13）。

### 影響

B 系列的資料不一致問題，多數來自 DB 交易與台鐵呼叫的先後順序沒有一致規則。

### 建議

- 每個 handler 只用一種交易寫法，由共用元件開啟與結束，handler 不自行管理連線與交易。
- 不在交易中等待外部回應：先在交易中記錄「準備做什麼」並 commit，再呼叫台鐵，結果回來後用另一個交易更新狀態；結果不明時交給對帳處理（STRANGLER_PLAN Phase 0「外部操作紀錄」）。
- commit 成功之前，不把交易內產生的值（單號、訂單）交給交易外的程式使用。

## OPT-011 機密由部署環境注入，啟動時檢查設定

- 記錄日期：2026-12-01
- 來源：Strangler Fig 規劃的檢討
- 狀態：待評估
- 相關：CODE_REVIEW「機密」一節

### 現況

- SFTP 密碼、webhook URL、加密後的連線字串放在 `appsettings.json`；`TrhSFTPConsoleService` 另有寫死的 SIT／PROD 帳密作為後備值。位置見 CODE_REVIEW「機密」一節。
- 2026-12-03（bf36f18）新增：限流用的 Redis 連線字串含明文密碼，放在 `appsettings.json:59` 並已 commit（值不列）。
- `Redis:ENV` 決定限流與監控的 Redis key 字首，預設為 `test`（`appsettings.json`、`Infrastructure/Throttling/RedisOptions.cs:18`）。正式區要在部署時手動改成 `prod`，忘了改且與測試區共用同一台 Redis 時，兩邊共用同一組限流 key。
- 設定缺漏或格式錯誤時，要到實際用到才會出錯，部分還會改用寫死的後備值。Redis 連線在 DI 註冊時建立（`Infrastructure/DependencyInjection.cs:90-95`），也沒有啟動檢查。

### 影響

- 機密跟著 repo 散布，任何能讀 repo 的人都拿得到，也無法只輪換而不改程式。
- 設定錯誤要到執行特定功能時才發現。

### 建議

- 機密改由部署環境注入（K8s Secret、Key Vault 等），repo 只留設定項名稱。
- 移除程式內寫死的後備帳密；讀不到設定就報錯。
- 設定以強型別 Options 綁定，加上 `ValidateOnStart()`，必填欄位缺漏或格式錯誤時程式不啟動。

### 注意

- 目前已在 repo 中的機密要視為外洩，搬移後要輪換；輪換清單包含 Redis 密碼。

## OPT-012 job 執行權與中斷後的接續

- 記錄日期：2026-12-01
- 來源：Strangler Fig 規劃的檢討
- 狀態：待評估
- 相關：B2、[STRANGLER_PLAN.md](STRANGLER_PLAN.md) 2.2 節、Phase 0「外部操作紀錄」
- 有兩個方向（A、B），實作時再依部署方式與處理量確認採用哪一個

### 現況

- 不可併發的 job 由 `SchedulerRunner` 呼叫 `TryAcquireLockAsync`，以 `ScheduledJobState.isRunning`、`lockedAt` 加 30 分鐘逾時取得執行權。鎖沒有記錄持有者，釋放時也不檢查是不是自己的鎖，執行中也不會延長。
- 可併發的 `Booking` 改在每張需求單上加 5 分鐘的鎖，但電文最長可執行遠超過 5 分鐘，鎖過期後會被另一輪接手（B2）。
- 2026-12-03（bf36f18）多了第三套：`Application/HostedServices/TrhThrottleMonitorHostedService.cs` 每分鐘執行限流監控，以 Redis `SET NX`＋TTL 50 秒當 leader 鎖（`:24-25,170-190`），不釋放、不比對持有者。各 pod 的計時器沒有對齊，TTL 50 秒短於 60 秒週期，鎖過期後到下一輪之間有 10 秒沒有鎖，其他 pod 的計時器在這段時間觸發時會取得鎖再執行一次（多寫一筆歷史、重複檢查）。Redis 未設定時各 pod 全部執行（類別註解寫「跳過」，與程式不符）。它直接呼叫 `TrhThrottleAlertJob.RunAsync`，不經 `SchedulerRunner`、不寫 `JobRunLog`，DB 的排程停用開關對它無效；同一個 job 也能經 `api/Schedule/ExecuteJob` 觸發，兩條路徑的互斥不共用。
- 三套機制各寫各的。

### 影響

- 執行時間超過鎖的期限時，另一台主機或下一輪會接手同一份工作；原本那一輪結束時還可能釋放掉別人的鎖。
- 多台主機部署時，同一份工作可能被同時處理。

### 說明：鎖為什麼要有期限

這裡的鎖分兩層：

| | SQL Server 內建的資料列鎖 | 程式以欄位做的鎖（`status`、`lockedAt`、`lockedBy`） |
|---|---|---|
| 誰處理 | SQL Server 在 `UPDATE` 時自動加上 | 程式自己寫入與清除 |
| 持續時間 | 到交易結束，通常幾毫秒 | 跨多個交易，可達數分鐘 |
| 處理者消失時 | 連線中斷即自動回滾、釋放 | 不會自動釋放，欄位停在「處理中」 |

`Booking` 的流程是先以一般 `SELECT` 撈出候選需求單，再逐張以條件式更新認領：

```sql
UPDATE Request SET status = 1, lockedAt = GETDATE(), lockedBy = @jobRunId
WHERE reqOrdrNo = @reqOrdrNo AND status IN (0, 2, 6)
```

兩輪同時認領同一張時，第一層的資料列鎖保證只有一輪更新成功，另一輪更新 0 筆就跳過。認領之後的數分鐘（呼叫台鐵劃位、確認、取消），靠的是第二層的欄位標記，處理完由 `MarkResultAsync` 寫回結果並清除。

第二層的鎖只有處理者自己會清除。處理者若在中途消失（主機當機、pod 被替換、程序被砍、連線中斷、卡死），欄位會一直停在 status = 1，沒有人再處理這張單。期限就是為了這種情況：超過期限仍未寫回結果，就推定處理者已消失，把單收回給別人做。

期限無法避免「處理者已消失但單據仍顯示處理中」，只能限制它持續多久。主機當機後的時間線：

1. 當機到期限到之前：status = 1、`lockedBy` 指向已不存在的執行，沒有人處理，前端看到的是處理中。
2. 期限到了也不會立刻恢復：回收在每一輪 job 開始時才執行（`SchedulerRunner` 第 0 步），要等下一次 job 執行才改回 0。
3. 下一輪撿到後才重新處理。

實際卡住的時間約為「鎖的期限＋到下一輪執行的間隔」。目前期限 5 分鐘，EDI 執行間隔待確認（STRANGLER_PLAN 待確認事項 Q2）。

目前的固定期限其實是在猜「超過 5 分鐘大概是死了」。猜錯時（處理者還活著，只是台鐵回應慢），兩輪會同時處理同一張單，原本那一輪最後寫回時還會蓋掉接手者的結果（B2）。

改用心跳後，期限的意義從「事情最多做多久」變成「多久沒有消息就當作已消失」：

- 活著的處理者定期更新心跳，處理多久都不會被收回。
- 真的消失時，判定時間可以設得短，較快被接手。
- 判斷錯誤時，持有者檢查讓原本那一輪寫不進去，不會和接手者衝突。

處理者消失無法完全避免，能做到的是三件事：盡快發現（心跳與短期限）、接手者不與原處理者衝突（持有者檢查）、接手者知道前面做到哪（外部操作紀錄與對帳，見下方建議）。

### 建議方向 A：租約與心跳

適用於多台主機、多輪同時處理不同單據。

- job 層級與單筆工作層級共用同一套租約：取得時寫入持有者（主機＋執行編號）與到期時間。
- 執行中定期延長到期時間（心跳）；延長失敗代表已被接手，立即停止，不再寫入。
- 釋放與更新狀態都加上 `WHERE 持有者 = 自己`，不會動到別人的工作。
- 單次外部呼叫的逾時必須短於租約期限。
- 回收不只依賴下一輪 job 開始時執行；可由獨立的定期檢查處理，讓卡住時間不受 EDI 執行間隔影響。

### 建議方向 B：單一執行者＋狀態續做

適用於單一 job 依序處理即可滿足處理量的情況，機制較少。

- job 層級以 SQL Server 的 `sp_getapplock` 保證同時只有一個在跑。這把鎖綁在連線上，主機當機、連線中斷時由 SQL Server 自動釋放，不需要期限、心跳與回收。
- 單據不另外加鎖：開始處理時把狀態改為「處理中」，有結果才改成結果狀態。下一次執行時，看到仍是「處理中」的單據，就代表上次中斷，先查證再接續（見下方共通項目）。
- 一輪內仍可平行處理多張單據，避免一張卡在台鐵時其他單據全部等待。
- 代價：整輪執行期間佔用一條 DB 連線以維持 `sp_getapplock`；不支援多台主機同時處理。

### 兩個方向共通：中斷後先查證再接續

台鐵端可能已保留或確認了一部分，但 DB 還沒記到，所以接手中斷的單據前一定要先查證，不能從頭重做。

- 依台鐵規格（`docs/trh_spec/`），TRH008「查詢訂單資料」以 `extOrderNo` 查詢訂單目前狀態與座位；`extOrderNo` 是我方產生的 UUID，在 TRH001 劃位時送出。另外 TRH001、TRH002、TRH005、TRH007 以 `extTransactionNo` 檢核重複，已成功的交易以同一序號重送會回 S10120。
- 一張需求單在一輪內可能送出多個 `extOrderNo`（不同票種組合、比較多個候選車次、批次降級重試），只知道「哪張需求單沒處理完」不夠，要知道送出了哪些 `extOrderNo`。
- 目前 `BookingJob` 在記憶體以 `Guid.NewGuid()` 產生 `extOrderNo` 後直接呼叫 TRH001，劃位成功後才寫入 Order／Ticket。
- 現有的 `ApiCallLog` 在呼叫結束後才寫入，呼叫進行中中斷就沒有紀錄，現況與重新設計見 OPT-014。
- 規則：呼叫會改變台鐵狀態的電文前，先把要送出的 `extOrderNo`、`extTransactionNo` 寫入 DB（記錄方式見 OPT-014）。接續時以這些紀錄呼叫 TRH008，依台鐵端狀態（已保留、已確認、查無）決定確認、取消或重新劃位。

### 注意

建單後觸發 job 的佇列（`JobTriggerQueue`）只存在記憶體、只負責叫醒 job，實際工作由 job 從 DB 撈取；佇列滿了或重啟時丟失訊息只會延後處理。這個設計在新架構保留。

## OPT-013 台鐵呼叫的限流（每個合作業者 ID 每秒 20 次）

- 記錄日期：2026-12-02
- 來源：台鐵呼叫上限的討論
- 狀態：待評估
- 相關：B4、B12、OPT-012、[STRANGLER_PLAN.md](STRANGLER_PLAN.md) Phase 0「共用台鐵 client」

### 前提

台鐵限制每個合作業者 ID 每秒最多 20 次呼叫。本系統設定只有一個合作業者 ID（`appsettings.json` 的 `TRH` 區段），所以 20 次是以下呼叫的總額：正式區所有主機、本系統所有呼叫台鐵的功能、公司內其他使用同一 ID 的系統（是否存在待確認）。

### 現況

2026-12-03 依 `bf36f18` 改寫。原本「只有 BookingJob 使用、本機 `TokenBucketRateLimiter` 每秒 8 次」的實作已被取代。以下位置相對於 `server_repo/LionTech.InAPI.CENTCTRLAPI/`。

新版實作：

| 項目 | 內容 | 位置 |
|---|---|---|
| 掛載點 | `TrhThrottleHandler` 掛在全部 14 個 `AddTrhHttpClient`（TRH001～009、101～105）；BookingJob 移除自己的閘門 | `Infrastructure/DependencyInjection.cs:112-169,281-282`、`Infrastructure/HttpClients/Handlers/TrhThrottleHandler.cs` |
| 在 pipeline 中的位置 | 在重試 pipeline 之內、單次逾時之內：重試 → 單次逾時（5 秒）→ 限流 → 送出。每次實際送出（含重試）都重新取額度；許可只包住單次送出，退避等待時已釋放 | `DependencyInjection.cs:276,279-282`、`TrhThrottleHandler.cs:23-24` |
| 速率 | Redis Lua 以「目前 UTC 整秒」為 key 做 `INCR`，固定時間窗，每秒 18 次 | `Infrastructure/Throttling/RedisTrhRateLimiterStore.cs:26-53,72-74`、`appsettings.json`（`TrhApiThrottle:PermitsPerSecond`） |
| 併發 | 跨 pod：Redis Sorted Set 全域號誌，上限 18、租約 60 秒；本機：`SemaphoreSlim` 20 | `Infrastructure/Throttling/ITrhConcurrencyLimiterStore.cs:40-49`、`Infrastructure/Throttling/ITrhApiThrottle.cs:82,121` |
| 等待方式 | 額度用完時睡到「下一整秒＋5～30ms 隨機」再搶，輪詢加 jitter，不是先到先得 | `ITrhApiThrottle.cs:229-278,298-310` |
| Redis 故障時 | 改用本機 `FixedWindowRateLimiter`，每 pod 每秒 9 次；全域併發維度停用，只剩本機 20；10 秒後再試 Redis | `Infrastructure/Throttling/ITrhRateLimiterStore.cs:27-43`、`ITrhApiThrottle.cs:75,170-191,244-254` |
| 監控 | 降級狀態、S00450／WAF／連線層失敗／重試耗盡計數、等待次數、峰值使用率、滿載秒數、全域併發數，全部記在 Redis。`TrhThrottleMonitorHostedService` 每分鐘寫一筆到 `TrhThrottleMetricsHistory`（保留 30 天）並執行 `TrhThrottleAlertJob`，達門檻發 Teams 告警；另有匿名的 `api/Watch/TrhThrottle/*` Dashboard | `Infrastructure/Throttling/ITrhThrottleMetrics.cs`、`Application/HostedServices/TrhThrottleMonitorHostedService.cs:133-167`、`Application/Services/Schedule/Jobs/TrhThrottleAlertJob.cs`、`Controllers/WatchDog/WatchServiceStatusController.cs:207-416` |

演算法名稱與實作不符：commit 歷程是固定時間窗 → Token Bucket → Token Bucket 加 BurstCapacity → 改回固定時間窗（Fixed Window Counter）。HEAD 是固定時間窗，但 `ITrhThrottleMetrics.cs`、`MockIntegrationTestController.cs` 的註解與測試頁 `wwwroot/trh-test.html` 仍寫 Token Bucket。`BurstCapacity` 設定已不存在。

#### 對照原建議：已涵蓋

| 原建議 | 現況 |
|---|---|
| 1 同一閘門、位於重試之內 | 已實作：所有 TRH client 經同一個 handler，每次送出（含重試）都取額度 |
| 2 跨主機共用額度 | 已採用 Redis 分散式限流（原列的第三個選項）。Redis 成為新的基礎設施相依；故障時回到各 pod 各算各的，見下方缺陷 N-03 |
| 3 留餘裕 | 已實作：上限 18（平均放行沒有做，見「未涵蓋」） |
| 6 連線許可只在送出期間佔用 | 已實作：退避在外層，等待時不佔許可 |
| 9 監控 | 部分完成：有失敗計數、歷史表、Teams 告警與 Dashboard。缺排隊等待時間、含重試的實際每秒送出次數；Dashboard 的「真實呼叫次數」取自 `ApiCallLog`，一個邏輯呼叫只算一筆，不含重試（見 OPT-014） |

#### 對照原建議：未涵蓋

| 原建議 | 現況 |
|---|---|
| 3 一秒內平均放行 | 未做。固定時間窗允許整秒開頭一次放 18 個，等待者又被安排在下一整秒開頭醒來，請求反而集中在每秒開頭 |
| 4 依優先順序分配 | 未做。所有電文共用同一把 key，TRH002 確認與 TRH001 新劃位、背景同步搶同一份額度 |
| 5 收到 S00450 時整體降速 | 未做。S00450 現在被列為可重試條件（`DependencyInjection.cs:246-248`），只計數、達門檻發 Teams，各呼叫照樣各自重試 |
| 6 重試預算 | 未做。TRH002 仍是 200 次／1800 秒（`DependencyInjection.cs:118-122`），其餘 10 次／60 秒，沒有全域重試總量上限 |
| 7 即時請求快速失敗 | 未做。沒有排隊上限，等待只會被單次 5 秒逾時打斷，接著重試，最長到整體逾時 |
| 8 減少呼叫次數 | 未變（`BookingJob.cs` 的 `MaxTicketsPerBatch = 9`） |

#### 新實作的缺陷

編號對應 [RECHECK_20261203.md](RECHECK_20261203.md) 第 2 節。

| 編號 | 問題 | 說明 |
|---|---|---|
| N-01 | 限流等待算在單次逾時內 | 單次逾時（5 秒，`DependencyInjection.cs:276`）在外、限流 handler 在內，排隊時間吃掉這 5 秒。排隊久的請求送到台鐵後很快被取消再重送；排隊中被逾時時記成「連線層傳輸性失敗」，監控誤報。Redis 呼叫 `ScriptEvaluateAsync` 沒帶 CancellationToken（`RedisTrhRateLimiterStore.cs:96-99`、`ITrhConcurrencyLimiterStore.cs:68-71`）。建議把限流移到單次逾時之外、重試之內，或單次逾時只計 HTTP 送出時間 |
| N-02 | 固定窗秒邊界最多 36 次 | 我方以各 pod 的 UTC 整秒切窗（`RedisTrhRateLimiterStore.cs:72-74`，用主機時鐘不用 Redis TIME），與台鐵的窗口相位無關。跨越我方窗口邊界的任意 1 秒內最多可送出 18＋18＝36 次 |
| N-03 | 降級額度寫死 2 台 | 降級時每 pod 9 次，設定註解寫「目前 2 個 pod，打對折」。擴充到 3 台以上就超量；只有部分 pod 連不到 Redis 時（一台用 Redis 共用 18、一台本機 9）合計可到 27；全域併發維度同時失效 |
| N-04 | Redis 掛掉時告警失效 | 降級狀態與所有失敗計數都寫在 Redis，Redis 故障時這些寫入是 no-op，告警 job 也從 Redis 讀（`ITrhThrottleMetrics.cs:7-9,224-238,318-331`）。只偵測得到單一 pod 連不上，Redis 整個故障這種最需要告警的情況反而偵測不到 |
| N-13 | 會改變狀態的電文也自動重試 | 所有 TRH client 共用同一套重試：`IsTransient`（含單次逾時）、WAF、S00450 都重試，TRH001／002／003／005／007 也不例外，且以同一份內容（同一 `extTransactionNo`）重送。已送達台鐵但我方逾時的請求重送後收到 S10120，被判為失敗，與台鐵實際狀態不一致；與 N-01 疊加。相關 OPT-009、OPT-014 |

另外，BookingJob 收到 S00451（尚未開放）時改判待重試，沒有次數、時間上限或退避（RECHECK N-07），持續狀態下會一直佔用共用的每秒額度。

### 影響

以下是改版前記下的影響。改版後「重試不扣額度」「各主機各算各的」已解決（Redis 正常時），其餘仍適用；新增的影響見上方缺陷。

- 大量訂票時仍會觸發台鐵端限流（程式內已有處理 S00450 與 WAF 拒絕頁的重試邏輯，表示實際發生過）。
- 確認（TRH002）被限流延遲時，已保留的座位可能在 30 分鐘後失效。
- 前端與外部系統的即時請求與背景 job 互相搶額度，沒有先後。

### 建議

以下是原建議，各項目前的完成狀況見上方「對照原建議」。第 1 項與第 2 項的 Redis 方案已實作。

1. 所有台鐵呼叫走同一個閘門：限流放在 HTTP handler 層、位於重試之內（重試 → 限流 → 送出），每次實際送出（含重試）都取一次許可。所有 TRH client 都掛上，不靠呼叫端自行限流。
2. 跨主機共用額度（額度以合作業者 ID 計，這項是必要的），依序考慮：
   - 以 DB 預約送出時間：每次送出前以一句 SQL 向 DB 預約送出時間，與 OPT-014 的呼叫紀錄一起做，不需 Redis。見下方「做法：以 DB 預約送出時間」。
   - 台鐵呼叫集中由單一程序送出，限流只在這個程序內做；可與 OPT-012 方向 B 一併考慮。
   - 分散式限流：多台主機以 Redis 等共用計數器。額度可用滿，但多維護一個元件。
   - 每台固定分配「總額 ÷ 台數」：最簡單，但用不滿額度，台數變動要改設定。
3. 留餘裕並平均送出：上限設在每秒 16～18 次；在一秒內平均放行（例如每 50 毫秒一次），不在整秒開頭一次放出全部。
4. 依優先順序分配：

   | 優先 | 電文 | 原因 |
   |---|---|---|
   | 高 | TRH002 確認、TRH003 取消 | 保留座位 30 分鐘後失效；取消用於釋放座位 |
   | 中 | 前端與外部系統的即時請求（查詢、退票、換票） | 有人在等回應 |
   | 低 | TRH001 新劃位、背景同步（TRH105、TRH008 逾時處理、商品與影片審核查詢） | 可延後 |

   以保留部分額度給高優先，或以優先佇列排隊實現。
5. 收到 S00450 時整體降速：由閘門暫時降低速率（例如減半），再逐步調回，不讓各呼叫各自重試。
6. 重試預算：重試總量不超過額度的一定比例（例如 10～20%）；檢討 TRH002 的 200 次重試；連線許可只在實際送出期間佔用，退避等待時釋放。
7. 即時請求設等待上限：排隊超過數秒即回「系統忙碌」，不無限等待。
8. 減少呼叫次數：能合併的合併（例如提高每次 TRH001 的張數上限）；餘座、可販售車站等查詢結果短時間快取。
9. 監控：記錄排隊等待時間、每秒實際送出次數、S00450 次數，作為調整上限的依據。

### 替代方案：以 DB 預約送出時間

現行程式已採用 Redis 固定時間窗，這個方案降為替代方案。以下情況才需要改用：要一併解決平均放行（N-02）、先到先送與優先順序（現行是輪詢搶額度）、降級額度依台數（N-03），且不想再維護 Redis；或決定不在正式區使用 Redis。若保留 Redis，上述缺陷也可在 Redis 上修（例如改滑動窗或預約時間的 Lua 腳本、降級時拒絕而非放寬）。

所有主機本來就連同一個 DB，OPT-014 也要求每次呼叫台鐵前先寫紀錄，所以限流可以和記錄一起在 DB 完成。每秒約 20 次的量對 DB 負擔很小。

不能用「先查最近一秒送了幾次，不到上限就送」：兩台主機同時查到 19 次會都送出。查詢與佔用名額必須在同一句 SQL 內完成。

新建一張小表 `TrhRateGate`，只記錄「下一個可送出的時間」，通常只有一列，分優先順序時每個優先一列：

```sql
CREATE TABLE dbo.TrhRateGate (
    gateId      varchar(30)  NOT NULL PRIMARY KEY,  -- 閘門名稱，例如 'lionTravel'；分優先時 'lionTravel-high'
    nextSlotAt  datetime2(3) NOT NULL,              -- 下一個可送出的時間
    intervalMs  int          NOT NULL               -- 每次送出的間隔；55 約每秒 18 次
);

INSERT dbo.TrhRateGate VALUES ('lionTravel', SYSDATETIME(), 55);
```

運作像抽號碼牌，只是號碼牌上印的是送出時間：`nextSlotAt` 為 10:00:00.000 時，A 抽到 .000、表內改成 .055；B 抽到 .055、表內改成 .110；依此類推，各自等到抽到的時間才送出。很久沒人抽時 `nextSlotAt` 已早於現在，下一個從「現在」起算，不會累積成一批同時送出。

不和 `TrhOperation`、`TrhCallAttempt` 放在一起：它不是紀錄，而是所有主機共用、持續被改寫的計數器；每次送出都更新同一列，表越小、這一列被鎖的時間越短。`intervalMs` 放在表內，降速時改這一欄，所有主機立即生效，不需重新部署。

每次送出前執行：

```sql
UPDATE dbo.TrhRateGate
SET nextSlotAt = DATEADD(MILLISECOND, intervalMs,
        CASE WHEN nextSlotAt < SYSDATETIME() THEN SYSDATETIME() ELSE nextSlotAt END)
OUTPUT deleted.nextSlotAt AS mySlot, SYSDATETIME() AS dbNow
WHERE gateId = @gateId
```

呼叫端拿到 `mySlot`（被分配的送出時間），等到該時間再送：

```csharp
var wait = mySlot - dbNow;          // 以 DB 的兩個時間相減，不受主機時鐘誤差影響
if (wait > TimeSpan.Zero)
    await Task.Delay(wait, ct);     // 非同步等待，不佔執行緒
// 時間到，送出
```

- 預約的 SQL 執行完，鎖與連線即釋放；等待期間不佔 DB 資源。
- 量少時 `nextSlotAt` 早已過去，拿到的就是現在，不需等待；量大時排在後面的要等，例如同時 36 個呼叫，最後一個約等 2 秒（36 × 55 毫秒）。
- 即時請求分配到的時間晚於現在數秒以上時，直接回「系統忙碌」，不等待；背景 job 可以等。
- 等待中被取消（例如請求逾時），該時段空著不用，不需歸還。
- 排隊等待的時間要計入電文的整體逾時（例如 TRH002 的整體時間上限），避免排很久才送出、已超過座位保留期限。

- 不會超量：SQL Server 對這一列加鎖，同時執行的呼叫依序取得不同時間。
- 平均分散：送出時間間隔固定，不會在整秒開頭集中送出。
- 先到先送：依執行順序分配，不需輪詢是否有空位。
- 時鐘一致：使用 DB 的 `SYSDATETIME()`，不受各主機時鐘差異影響。
- 與紀錄合併：取得送出時間後寫入 OPT-014 的 `TrhCallAttempt`。


與 OPT-014 的 `TrhCallAttempt` 不合併，分開兩張表，但在同一次 DB 往返中寫入：

```sql
DECLARE @slot TABLE (mySlot datetime2(3), dbNow datetime2(3));

UPDATE dbo.TrhRateGate
SET nextSlotAt = DATEADD(MILLISECOND, intervalMs,
        CASE WHEN nextSlotAt < SYSDATETIME() THEN SYSDATETIME() ELSE nextSlotAt END)
OUTPUT deleted.nextSlotAt, SYSDATETIME() INTO @slot
WHERE gateId = @gateId;

INSERT dbo.TrhCallAttempt (operationId, attemptNo, scheduledAt)
SELECT @operationId, @attemptNo, mySlot FROM @slot;

SELECT mySlot, dbNow FROM @slot;
```

`OUTPUT ... INTO` 的目標表不能有外鍵，`TrhCallAttempt` 有外鍵指向 `TrhOperation`，所以先寫入表變數再 INSERT。

| | 合併（以 `TrhCallAttempt` 決定送出時間） | 分開、同一次往返寫入（採用） |
|---|---|---|
| 做法 | 新增嘗試時，送出時間取「目前最晚一筆＋間隔」 | gate 一列分配時間，同批寫入 attempt |
| 寫入次數 | 每次嘗試一次 | 兩句 SQL，一次往返 |
| 併發控制 | 「查最晚一筆再新增」不是單一動作，需 `UPDLOCK`／`HOLDLOCK` 鎖索引尾端（較複雜、易死結），或以時段編號為唯一鍵、撞號換下一號（高峰時大量重試與錯誤） | 鎖 gate 一列即可 |
| 寫入失敗 | 紀錄寫不進去就不能送出，紀錄表成為關鍵路徑 | attempt 寫入失敗可另行處理，不影響分配 |
| 清理舊資料 | 刪除會與高頻新增搶鎖 | 清理 attempt 不影響 gate |
| 設定（間隔、優先分道、降速） | 仍需另外存放，多半還是要一張設定表 | 放在 gate 表 |

attempt 記下分配到的 `scheduledAt`，與實際送出時間比對即為排隊等待時間，可作為監控資料。

規則：

- 每次實際送出（含重試）都要重新預約，所以放在 HTTP handler 層，不是在記錄 `TrhOperation` 時預約。
- 優先順序：分成多列（例如高優先每秒 8 次、低優先每秒 10 次）各自預約，合計不超過上限。缺點是高優先未用完的額度低優先用不到。
- 收到 S00450 時調大 `intervalMs`（例如加倍），再逐步調回。
- DB 無法連線時不呼叫台鐵，與 OPT-014「沒記錄就不呼叫」一致。

### 待確認

- 公司內是否有其他系統使用同一個合作業者 ID 呼叫台鐵；有的話要協調額度分配。
- 台鐵計算每秒 20 次的時間窗口（每個整秒重新計算，或任意連續一秒）。
- SIT 與正式區是否使用不同的合作業者 ID。
- 正式區主機台數（Pod 數）：降級額度（每 pod 9 次）是否超量取決於此。
- 正式區是否已有 Redis、連線設定與高可用方式，以及 `Redis:ENV` 是否已設為 `prod`。

## OPT-014 台鐵呼叫紀錄重新設計（取代 ApiCallLog）

- 記錄日期：2026-12-02
- 來源：OPT-012 查證 `ApiCallLog` 記錄時機的討論
- 狀態：2026-12-16 決定不建新表，改為擴充 `ApiCallLog`、送出前先寫、有結果時更新，見 [NEW_ARCHITECTURE.md](NEW_ARCHITECTURE.md) D9「呼叫紀錄」。以下為原設計，保留作為背景
- 相關：OPT-008（追蹤編號）、OPT-012（中斷後接續）、OPT-013（限流監控）、OPT-007（DDL 管理）、CODE_REVIEW 機密一節、[STRANGLER_PLAN.md](STRANGLER_PLAN.md) Phase 0「外部操作紀錄」

### 現況

`ApiCallLog` 是所有台鐵電文共用的紀錄，寫入點在 `Infrastructure/HttpClients/Core/ApiClientHelper.cs` 的 `PostAsync`；`GetETicketService` 另外自行寫入。

| 問題 | 說明 |
|---|---|
| 呼叫結束後才寫入 | 呼叫前只在記憶體建立，`finally` 才 INSERT。呼叫進行中（送出後、`finally` 前）中斷就沒有紀錄，而這段正是結果最不確定的時候，重試加逾時可能長達數分鐘（B2、B4） |
| 寫入失敗被吞掉 | INSERT 失敗只寫 log，不影響主流程，紀錄可能缺漏 |
| 重試合併成一筆 | 只有 `retryCount`，看不到每次嘗試的結果（逾時、WAF、S00450），無法統計實際送出次數 |
| 查不到業務單據 | 沒有需求單號、`extOrderNo`、`extTransactionNo` 欄位，只能對 `requestJson` 做 `LIKE`。索引各環境不一致：repo 沒有建索引腳本，本機只有 PK 與 `IX_ApiCallLog_transCode (transCode, requestAt)`；程式註解另提到測試區手動建了 `IX_ApiCallLog_RequestAt (requestAt) INCLUDE (transCode)`（`Infrastructure/Repositories/Logging/ApiCallLogRepository.cs:93-95`），呼叫端以 try/catch 降級處理查詢失敗。BookingJob 帶入的 `ordrProd` 等是外部訂單資訊，不是需求單號 |
| 明文個資 | `requestJson`、`responseJson` 為未加密原始 JSON，含旅客證號等；同時保存加密後內容、加密金鑰、IV、tag，內容重複 |
| 沒有保存期限 | 只增不刪，每筆含多個 `nvarchar(max)` |
| 交易序號各自產生 | `extTransactionNo` 在 13 處以「寫死的合作業者代碼＋日期＋時間＋亂數」各自組成，唯一性靠亂數 |

2026-12-03（bf36f18）：寫入方式未變，多了以下變化。

- 多了讀取者：匿名的限流 Dashboard（`api/Watch/TrhThrottle/History`、`ApiCallStats`）以 `transCode LIKE 'TRH%'` 加 `requestAt` 區間、`SUM(CASE WHEN apiSuccess …)` 彙總 `ApiCallLog`，查詢區間最長 30 天（`ApiCallLogRepository.cs:87-131`、`Controllers/WatchDog/WatchServiceStatusController.cs:283-298,362-391`）。上述兩個索引都不涵蓋 `apiSuccess`，仍要回表。
- Dashboard 把這兩支查詢的結果標為「真實呼叫次數」，但 `ApiCallLog` 一個邏輯呼叫只寫一筆（重試只記 `retryCount`），`requestAt` 是排隊前的時間，所以不含重試，與實際送出次數不同。
- `ApiClientHelper` 在重試耗盡時另外對 Redis 計數（`ApiClientHelper.cs:153,263,281`），供限流監控使用。

本機 DB 的 `ApiCallLog` 只有 5 筆，沒有實際資料可對照，以上依程式碼與資料表結構判斷。

### 設計原則

- 呼叫前先記錄，沒記錄就不呼叫：會改變台鐵狀態的電文，記錄寫入失敗時中止呼叫，不再吞掉。
- 一個業務操作一筆、每次 HTTP 嘗試一筆、原始內容另存：三種資料的用途、筆數、保存期限、存取權限都不同，不放在同一張表。
- 以台鐵端的識別碼為主鍵概念：`extTransactionNo` 唯一、`extOrderNo` 可查詢，與 TRH008 查證、S10120 重複檢核直接對應。
- 交易序號集中產生：由 DB sequence 產生 `extTransactionNo` 的流水號部分，合作業者代碼從設定讀取。

### 資料表（初步）

`TrhOperation`：一個業務操作一筆（例如「對需求單 X 的某一批送 TRH001 劃位」）。

| 欄位 | 說明 |
|---|---|
| `operationId` | bigint identity，主鍵 |
| `transCode` | 電文代碼 |
| `refType`、`refNo` | 所屬業務單據，例如 `Request`／需求單號、`Ticket`／票號 |
| `extOrderNo` | 送出的外部訂單編號 |
| `extTransactionNo` | 送出的交易序號，唯一 |
| `traceId` | 追蹤編號（OPT-008） |
| `ownerRunId` | 發出呼叫的 job 執行或請求（OPT-012） |
| `status` | 0 已記錄未送出、1 已送出未知結果、2 成功、3 台鐵業務錯誤、4 結果不明待查證、5 已查證 |
| `msgCode` | 台鐵回應代碼 |
| `createdAt`、`sentAt`、`completedAt`、`reconciledAt` | 各階段時間 |
| `reconcileNote` | 查證結果（例如 TRH008 回傳的最新交易序號是否為本筆） |

索引：`extTransactionNo` 唯一；`refType, refNo`；`extOrderNo`；`status IN (1, 4)` 的篩選索引，供查證 job 掃描。

`TrhCallAttempt`：每次實際送出一筆（含重試）。

| 欄位 | 說明 |
|---|---|
| `attemptId` | bigint identity，主鍵 |
| `operationId` | 所屬操作 |
| `attemptNo` | 第幾次 |
| `scheduledAt` | 限流分配到的送出時間（OPT-013），與 `startedAt` 相減為排隊等待時間 |
| `startedAt`、`durationMs` | 開始時間與耗時 |
| `outcome` | 成功、業務錯誤、逾時、WAF 拒絕、S00450、連線錯誤 |
| `httpStatus`、`msgCode`、`errorMessage` | 細節 |

用途：OPT-013 的每秒實際送出次數、S00450 次數、回應時間統計。寫入失敗可容忍。

`TrhPayload`：原始內容，與操作一對一。

| 欄位 | 說明 |
|---|---|
| `operationId` | 主鍵 |
| `requestJson`、`responseJson` | 遮罩個資後的內容，或整段以本系統金鑰加密 |

- 不再保存送給台鐵的密文、加密金鑰、IV、tag；有明文（遮罩後）即可，保存兩份只增加外洩面。若需要作為與台鐵爭議時的證據，改為另議保存方式。
- 存取權限與保存期限獨立設定。

### 寫入流程

1. 準備呼叫：在獨立的短交易中 INSERT `TrhOperation`（status 0），由 sequence 取得 `extTransactionNo`，commit。失敗則不呼叫。
2. 送出前 UPDATE 為 1（已送出）。
3. 每次 HTTP 嘗試結束，INSERT 一筆 `TrhCallAttempt`。
4. 最終結果：UPDATE `TrhOperation` 為 2 或 3（條件 `WHERE operationId = @id AND status = 1`），寫入 `TrhPayload`。
5. 逾時或結果無法判斷：UPDATE 為 4，交給查證。

status 0 與 1 分開，是為了區分「確定沒送出」與「可能已送達台鐵」：中斷時停在 0 的可以直接放棄或重送，停在 1 的一定要查證。

### 查證（對帳）

- 定期掃描 status 1（超過一定時間且發出者已不在）與 4 的操作，以 `extOrderNo` 呼叫 TRH008。
- TRH008 回傳該訂單「最新一次的操作交易序號」，與本筆 `extTransactionNo` 比對，即可判斷本次操作是否已在台鐵端生效（適用劃位、確認、退票、換票）。
- 依結果更新為 5，並回寫業務資料表（Order、Ticket 等）或交由 OPT-012 的接續流程處理。
- 重送同一筆操作時沿用同一個 `extTransactionNo`：TRH001、TRH002、TRH005、TRH007 對已成功的序號回 S10120，不會重複生效；收到 S10120 再以 TRH008 取得結果。

### 保存與清理

- `TrhOperation`：保留較久（對帳、稽核需要），期限依業務決定。
- `TrhCallAttempt`：保留較短，例如 30～90 天，供監控與問題追查。
- `TrhPayload`：最短，只保留問題追查需要的期間。
- 以定期 job 分批刪除，避免一次大量刪除鎖表。

### 移轉

- 依 OPT-007 以遷移腳本建立新表。
- 新的共用台鐵 client（STRANGLER_PLAN Phase 0）寫新表；舊程式繼續寫 `ApiCallLog`，該組替換完成後停止。
- 所有呼叫台鐵的地方都換到新 client 後，`ApiCallLog` 改為唯讀保留到期限，再刪除。
- 限流 Dashboard 依賴 `ApiCallLog`，替換時要改讀 `TrhCallAttempt`。`TrhCallAttempt` 每次送出一筆，正好能提供 Dashboard 目前缺的「含重試的實際送出次數」，這也是建這張表的理由之一。

### 待確認

- 對帳與稽核需要保留操作紀錄多久；與台鐵發生爭議時需要哪些證據。
- 遮罩規則：哪些欄位屬個資（旅客證號、姓名、電話等）。
- 合作業者代碼（目前寫死 `0000000002`）是否各環境相同，改由設定提供。
- `GetETicketService` 自行組一筆 `ApiCallLog` 寫入（`GetETicketService.cs:99,186`），用途是記錄電子車票請求，不屬台鐵呼叫；移轉時決定改寫到一般 log 或另外的存取紀錄。`UpdateOverTimeTicketJob` 注入了 repository 但沒有使用；`GetByIdAsync` 沒有呼叫者。

---

## OPT-015 時間的取得來源與型別統一

- 記錄日期：2026-12-02
- 來源：資料表設計盤點的時間欄位討論
- 狀態：待評估
- 相關：[CODE_REVIEW_ISSUES_20261127.md](CODE_REVIEW_ISSUES_20261127.md) L-14（時區不是台北就差 8 小時）；[DB_DESIGN_AUDIT_20261202.md](DB_DESIGN_AUDIT_20261202.md) K-01（DB 時鐘與程式時鐘混用）、K-02（全庫使用 datetime）、H-02（報表重跑停在舊版本）、H-07（匯入解析失敗寫入假值）；OPT-007（DDL 管理）

### 現況

取得「現在時間」有四種寫法（第四種為 2026-12-03 複核 bf36f18 時新增），同一流程內也會混用：

| 寫法 | 處數 | 例 |
|---|---|---|
| 程式 `DateTime.Now`（應用程式主機的本地時間） | 182（bf36f18，全 repo `.cs`；6cf3ff9 為 171） | BookingJob 判斷可訂窗口、finishAt |
| SQL `GETDATE()`（DB 主機的本地時間） | 31 個檔案，另有各表 DEFAULT | 撿單條件、lockedAt、createdAt |
| 程式 `DateTime.UtcNow.AddHours(8)` | 3 | `TRH101Service.cs:157`、`TRH103Service.cs:108`、`ProductService.cs:546` |
| 程式 `DateTime.UtcNow`，以 UTC 寫入 DB | 新限流監控；`DateTime.UtcNow` 全部出現次數由 3 增為 15 | `TrhThrottleMetricsHistory.recordedAt`（`Application/HostedServices/TrhThrottleMonitorHostedService.cs:143`）；限流視窗以各 pod 的 UTC 整秒切分（`Infrastructure/Throttling/RedisTrhRateLimiterStore.cs:72-74`） |

- 新表 `recordedAt` 存 UTC，`ApiCallLog.requestAt` 存主機本地時間，限流 Dashboard 以 `TimeZoneInfo.Local` 互轉後依分鐘對齊（`Controllers/WatchDog/WatchServiceStatusController.cs:283-298`）。這是全庫第一個存 UTC 的欄位，欄位本身看不出時區，只有 entity 註解說明。

- 撿單用 DB 的時間判斷，處理時改用程式主機的時間；同一張需求單的 lockedAt 用 DB 時間、finishAt 用程式時間。
- 資料型別全部是 `datetime`，只有日期意義的欄位（日報的交易日、人工退票的乘車日）也用 `datetime`，帶著時分秒。
- 解析失敗或缺值時，以 `DateTime.Now` 或 `DateTime.MinValue.AddDays(1)` 當預設值寫入。

### 影響

- 應用程式主機或 DB 主機的時區只要有一個不是台北，送台鐵的交易時間、退換票期限、鎖逾時、可訂窗口都會差 8 小時；兩台主機時間不同步時，鎖的回收時機也會失準；台鐵限流的時間窗也以各 pod 主機時鐘切分（不用 Redis TIME），各 pod 時鐘不同步時窗口邊界不一致。
- 日期欄位帶時分秒，造成「刪除用帶時間的起日、重建用整天」對不上，起日當天的報表停在舊資料。
- 假值以合法日期進表，事後分不出是真實時間還是缺值；`MinValue` 寫入 `datetime` 會溢位（下限 1753 年）。
- 「現在時間」散落各處，測試無法固定時間，跨日、月底、期限邊界的情境難以驗證。

### 建議

1. **時區**：所有時間一律是台灣時間。乘車日、發車時間、退換票期限、報表的交易日本來就是台灣的日曆與時鐘，與台鐵交換的也是台灣時間，不需要改存 UTC。
2. **取得來源只有一個**：業務判斷用的「現在」一律由程式取得。
   - 以注入的時鐘（.NET 8 的 `TimeProvider`）取得台灣時間，不直接呼叫 `DateTime.Now`。
   - SQL 中需要「現在」的條件改用參數（`@now`）傳入，不在 WHERE 或 SET 裡用 `GETDATE()`。
   - 資料表的 `createdAt` 等稽核欄位可以保留 `DEFAULT GETDATE()`，但前提是確認 DB 主機時區為台北；它們只作紀錄，不參與業務判斷。
3. **型別**：
   - 只有日期意義的欄位用 `date`。
   - 時間點用 `datetime2(0)`；需要毫秒的（例如呼叫紀錄、限流）用 `datetime2(3)`。
   - 只有「事件發生時間」才考慮 `datetimeoffset`，乘車日、發車時間等業務時間維持當地時間。
4. **日期範圍一律半開區間**：`>= 起日 AND < 迄日的隔天`，起訖都用 `date`，不用帶時分秒的值。
5. **不用假值**：缺值或解析失敗時寫 NULL，或整筆拒絕並記錄；不以 `DateTime.Now`、`MinValue` 代替。

### 為什麼不用 unix timestamp

- 業務時間是「台灣的哪一天、幾點」，不是全球唯一的時間點；存 timestamp 每次查詢都要換算回台灣時間。
- 報表以日、月、季彙總，日期型別可以直接分組、依日期建索引；timestamp 要先轉換，轉換寫在欄位上會讓索引用不到。
- 維運與財務會直接查 DB，日期型別一眼看得懂。
- timestamp 能避免的「時區混用」問題，用建議 1、2 的規則同樣可以避免。

### 注意

- 正式區應用程式主機與 DB 主機的時區設定未知，要先向維運確認；若不是台北，建議 2 的時鐘需要明確換算到台灣時間。
- 欄位型別變更依 OPT-007 以遷移腳本進行；`datetime` 改 `datetime2`、只有日期的改 `date` 可以直接轉換既有資料，但相關索引需重建。
- 改用注入時鐘後，各 Service 與 Job 的建構子都會多一個相依，可隨各群組替換時一起處理（STRANGLER_PLAN）。
