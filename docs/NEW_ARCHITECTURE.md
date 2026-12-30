# 新結構設計決策

- 舊程式的盤點與行號（第 2 節與文中引用）依 `testing` 分支 `bf36f18`（2026-12-03），之後的版本行號會有出入
- 舊程式路徑相對於 `server_repo/LionTech.InAPI.CENTCTRLAPI/`
- 狀態欄：提議＝待使用者確認；已定＝已確認、還沒實作或屬規範；已實作＝程式已照做。待決定的問題見第 7 節
- 相關文件：[STRANGLER_PLAN.md](STRANGLER_PLAN.md)（替換順序、發版切換、Phase 0）、[OPTIMIZATION_BACKLOG.md](OPTIMIZATION_BACKLOG.md)（各項優化的來由）、[RECHECK_20261203.md](RECHECK_20261203.md)（舊程式現況）、[REPLACE_LEGACY_API.md](REPLACE_LEGACY_API.md)（取代一支舊 API 的順序）、[SCHEDULER_DESIGN.md](SCHEDULER_DESIGN.md)（排程設計）、[FRAMEWORK_BASIC_AUTH.md](FRAMEWORK_BASIC_AUTH.md)（框架 Basic 驗證的調查）

---

## 0. 目標、呼叫端與並存方式

### 0.1 目標

最終完全拋棄舊程式。新程式寫在新專案 `Centctrl.Api`，它的共用元件是最後要留下來的正式版本，照最終的樣子設計，不遷就舊程式的寫法。

### 0.2 呼叫端

| 呼叫端 | 端點 | 認證 | 欄位與格式的依據 |
|---|---|---|---|
| 前端 Railway（`/Users/jophiel/DATA/web/www/Lion/Railway`） | API 規格 `FunctionList` 所列端點 | SSO 後的登入 cookie（進站網址帶 `UserID`／`SystemID`／`SessionID`，先呼叫 `SerpSingleSignOn`） | 甲方 API 規格：`Railway/api/` 下最新的 `台鐵假期_API_*.xlsx`，文字版 `Railway/api/EXTRACT.md` |
| 其他部門的系統 | 免驗證端點（清單見 [STRANGLER_PLAN.md](STRANGLER_PLAN.md) 附錄 A） | 目前免驗證 | 舊版實際行為 |

前端經自己容器的 `server.js` 反向代理，把 `/api` 轉給本服務。前端目前全部對 mock 開發。

### 0.3 並存方式

舊專案（主程式）參考 `Centctrl.Api`，一起編譯、一起部署，對外是同一個服務、同樣的 URL。

| 工作 | 做法 |
|---|---|
| 新增 API | 寫在 `Centctrl.Api`，路徑在 `/api/v2/` 下 |
| 取代一支舊 API | 在 `Centctrl.Api` 寫好新版，路徑為 `/api/v2/<資源>/<動作>`（全部小寫，例如 `/api/v2/request/list`；命名見 `ApiSpec/GUIDE.md`）。舊版留在原路徑、程式不動，回應帶停用標頭（Deprecation、Sunset，`ApiSpec/common/envelope.md`）；舊 job 在新 job 上線的同一次發版刪除（STRANGLER 5.1） |
| 停用舊版 | 呼叫端依 v2 規格改接，在 Sunset 期限（2027-01-31）前完成；端點呼叫量紀錄確認沒有呼叫後刪除舊版 |
| 全部取代完 | 主程式的組裝移進 `Centctrl.Api`，刪除舊專案（第 6 節） |

新舊版本以路徑區分，不設切換開關：呼叫端改接 v2 後發現問題，可暫時改回舊版路徑；新版本身出問題時重新部署上一版。

---

## 1. 方針

每一項決策都要能回到下面其中一條。檢驗標準用來在寫程式和 review 時核對。選擇做法時以最適合、最簡單、最有效率為準，團隊是否熟悉不列為考量。

| # | 方針 | 內容 | 檢驗標準 |
|---|---|---|---|
| P1 | 低耦合 | 功能之間不互相呼叫；新程式不依賴舊程式 | `Centctrl.Api` 不參考舊專案（編譯器保證）；刪掉一個功能資料夾，其他功能仍能編譯、測試仍通過 |
| P2 | 依功能切分 | 一支 API 的端點、輸入、檢核、處理、SQL 放同一個資料夾 | 改一支 API 只動一個資料夾 |
| P3 | 新增 API 成本低 | 驗證、授權、錯誤、log 由共用管線處理，handler 只寫業務 | 一般 API 一個程式檔、不手動註冊 DI 與端點；台鐵電文只寫 Input／Output 模型 |
| P4 | 可完整測試 | 時間、外部呼叫、ID 產生可替換；每支 API 能以 HTTP 黑箱測試在本機 DB＋mock 上跑 | 測試結果不受執行時刻與外部網路影響 |
| P5 | 完整的單元測試 | 不需要 DB 的邏輯（檢核、狀態轉換、計算、台鐵 client 的重試與逾時）都有單元測試 | 每條檢核規則、每個錯誤碼、每個分支都有測試案例 |
| P6 | 預設安全 | 新端點預設要登入，匿名要明確宣告 | 一支測試列出所有匿名端點並與白名單比對 |
| P7 | 正確性靠 DB 保證 | 防重複、防覆寫用唯一約束、條件式更新、交易，不靠先讀後判斷 | 同一請求並發送出只有一筆成立 |
| P8 | 失敗可預期 | 呼叫端的錯回 4xx、系統的錯回 5xx；外部呼叫有明確的逾時、重試、對帳規則；會改變台鐵狀態的操作先記錄要做什麼 | 每種失敗情境都有測試，並有 log 或紀錄可追查 |
| P9 | 與舊程式並存、可拋棄舊程式 | 舊版路徑不變，新版在 `/api/v2/`；不改舊程式；新程式不依賴主程式的全域行為；並存期間必須共用的狀態由主程式轉接 | 新程式上線不改舊檔案（例外：主程式的組裝與轉接，含停用標頭的中介層；取代時刪除舊 job）；移除舊主程式後新程式行為不變 |
| P10 | 不加沒有必要的抽象 | 只在需要替換的邊界用介面（外部 API、時間、DB 連線、並存期間的轉接）；只有一個實作的類別不建介面；不引入用不到的框架 | review 時每個新介面都要說得出第二個實作（含測試用假物件、轉接類別）是什麼 |

取捨：

- P3 與 P2、P6：共用管線處理掉樣板後，從單支 API 看不出套了哪些行為。做法是在端點上用 attribute 宣告（授權、冪等），讓宣告留在端點旁邊。
- P5 與 P10：單元測試需要可替換的相依，但不為了測試而給每個類別加介面。不需要 DB 的邏輯抽成不依賴 IO 的類別或方法直接測；需要 DB 的部分用黑箱測試涵蓋，不 mock repository。
- P9 與 P6：舊的免登入規則依控制器名稱判斷，只作用在 MVC controller；新程式用 Minimal API（D2），不受影響。P6 的匿名端點測試確認新程式的匿名端點都在白名單內。

---

## 2. 現有元件的處理方式

依 `bf36f18` 程式碼盤點。

- 自有：`Centctrl.Api` 自己實作正式版本，舊程式的寫法只作參考。
- 轉接：並存期間必須與舊程式共用同一份狀態，`Centctrl.Api` 定義介面，主程式寫轉接類別（第 5 節），收尾時刪除。
- 不使用：新程式不需要。

| 舊元件 | 位置 | 處理 | 理由 |
|---|---|---|---|
| 回應外框 `ApiResult`／`ResponseBaseModel`（`success, rCode, rDesc, traceId, data`） | `Common/ApiResult.cs`、`DTOs/ResponseBaseModel.cs` | 自有 | JSON 結構與舊版相同，由契約測試保證；前端依賴此格式 |
| `ApiException`、`ApiErrorCode`、例外 middleware | `Common/ApiException.cs`、`Common/ApiErrorCode.cs`、`Common/ApiExceptionMiddleware.cs` | 自有 | 錯誤碼沿用同一套規則（S／B／T 開頭）；舊 middleware 只認得舊的例外型別 |
| 檢核失敗回 S4000 | `Common/ModelValidationSetup.cs:17`（全域 `ApiBehaviorOptions`） | 自有 | 全域設定，收尾時會跟舊主程式一起消失 |
| 預設要登入 | `Program.cs:168-176`（全域 `AuthorizeFilter`） | 自有 | 同上 |
| `ICurrentUser` | `Common/Auth/CurrentUser.cs:45-70` | 自有 | 從同一組 claims 讀，內容很少 |
| 登入 cookie 與 SSO | `Program.cs:136-161`、`Application/Services/SerpVerification/SerpSingleSignOn.cs` | 轉接 | 並存期間只能有一套 cookie 設定，由主程式負責；新程式只讀 claims，v2 的登入（`/api/v2/auth/login`）也用同一套。cookie 設定在收尾時移進 `Centctrl.Api` |
| DB 連線（連線字串解密） | `Infrastructure/Persistence/DbConnectionFactory.cs:40-61` | 自有 | 解密用的 `Security.Decrypt` 來自套件 `LionTech.Utility`，`Centctrl.Api` 直接參考該套件 |
| `RepositoryBase` | `Infrastructure/Persistence/RepositoryBase.cs` | 不使用 | 寫入時記錄 SQL（`:77,99`），且以 repository 類別為單位，與 D5 不同 |
| `ITransactionExecutor` | `Infrastructure/Persistence/TransactionExecutor.cs` | 不使用 | 失敗時把整筆交易的 SQL 與參數寫進 `TransactionErrorLog`（`:91-163`），含個資（DB 盤點 I-03）並可被重放（C-06） |
| 台鐵限流 `ITrhApiThrottle` 與 Redis store | `Infrastructure/Throttling/` | 轉接 | 新舊程式必須共用同一份每秒額度，總量才不會超過台鐵上限 |
| 加解密 `AesHelper` | `Infrastructure/HttpClients/Security/AesHelper.cs` | 自有 | 演算法（RSA-OAEP＋AES-GCM）照搬；舊版以 `Console.WriteLine` 印出 AES 金鑰（`:94`），新版不印 |
| `ApiClientHelper`、`AddTrhHttpClient` | `Infrastructure/HttpClients/Core/ApiClientHelper.cs`、`Infrastructure/DependencyInjection.cs:178-288` | 不使用 | 加密、紀錄、錯誤轉換綁在一起；限流在單次逾時之內（N-01），會改變狀態的電文也自動重試（N-13） |
| `SchedulerRunner`、`IScheduledJob` | `Application/Services/Schedule/` | 不使用 | 鎖沒有持有者檢查（DB 盤點 F-04），且由外部排程器觸發；新 job 用自己的排程（D16） |
| JSON 日期 converter | `Common/Json/DateTimeJsonConverters.cs` | 自有 | 專案沒有全域 JSON 設定，日期格式靠屬性逐一標註（58 處）；新程式在 `AddCentctrlApi()` 統一設定（D2） |

---

## 3. 決策

### D1 新程式放在獨立專案 `Centctrl.Api` ─ 已實作

- `Centctrl.Api` 是 class library，舊專案（主程式）以專案參考引用它，並在啟動時呼叫 `AddCentctrlApi()` 與 `MapCentctrlApi()`。
- `Centctrl.Api` 不參考舊專案，新程式在編譯上就無法呼叫舊程式（P1）。
- `Centctrl.Api` 與測試專案 `Centctrl.Api.Tests` 都放在 `server_repo/` 底下，與 `LionTech.InAPI.CENTCTRLAPI/` 並列。收尾時 `Centctrl.Api` 成為主程式（第 6 節）。
- CI（Azure DevOps 建置 #20261203.4 的 log）：docker build context 是 repo 根目錄，Dockerfile 先 `COPY . .`，再對所有路徑不以 `Tests.csproj` 結尾的 csproj 執行 `dotnet restore`，最後 `dotnet build` 主程式 csproj。`Centctrl.Api` 會被複製、restore，並經主程式的專案參考一起建置，不必改 CI。
- 套件來源只有 `https://api.nuget.org/v3/index.json` 與公司的 nexus（`nexus.liontravel.com/repository/nuget-hosted`），`Centctrl.Api` 用的套件必須來自這兩處。
- 不另開服務：另開服務要改反向代理分流、共用登入 cookie 與 DataProtection 金鑰、另建 CI/CD，並另外防止兩邊的排程處理同一批資料。

### D2 端點寫法：Minimal API＋共用處理流程 ─ 已實作

- 一支 API 一行註冊，路徑為 `/api/v2/<資源>/<動作>`（全部小寫，例如 `/api/v2/request/list`），不沿用舊版路徑：

  ```csharp
  api.MapApiPost<RequestListRequest, RequestListHandler>("/request/list")
  ```

- 每支 API 都走同一個處理流程 `Shared/Http/ApiPipeline`，依序：登入與授權（D8）→ 讀 JSON → 檢核（D4）→ 呼叫 handler → 包回應外框；任何一步的錯誤都轉成外框回應（D7）。handler 只寫業務邏輯（P3）。
- 自己讀 JSON，不用框架的參數繫結：框架繫結失敗時，錯誤發生在 endpoint filter 之前，無法回「{名稱}格式錯誤」（ApiSpec/common/rules.md）。
- 回應：handler 回傳資料，由處理流程包成 `success, rCode, rDesc, traceId, data`；回傳 `IResult`（例如車票 PDF、報表匯出）時原樣輸出。
- 不用 MVC controller：舊的免登入命名規則（`TrhAllowAnonymousConvention`）與全域 `AuthorizeFilter` 只作用在 MVC controller，對新程式沒有影響；處理流程集中在一處，比 controller 加 filter 簡單。
- JSON 使用框架預設（欄位名稱轉成小寫開頭、null 照常輸出），C# 屬性名稱依此轉成規格的欄位名稱，由規格比對測試確認。日期欄位是字串，handler 依規格格式輸出。
- 回應沒有值時依型別輸出（ApiSpec/common/types.md）：字串為 `""`，陣列為 `[]`，其他為 null。回應模型的字串屬性宣告為不可為 null，handler 把 DB 的 null 轉成 `""`。
- 檔案上傳端點用 `MapApiUpload`（`multipart/form-data`，指定整個請求的大小上限）：請求類別的 `IFormFile` 屬性對到同名的檔案 part，字串屬性對到同名欄位，其餘流程相同。
- 欄位名稱、型別、格式依 `ApiSpec/` 的規格。規格只寫介面；計算方式、挑選資料的順序等後端邏輯寫在 handler 的註解並由測試涵蓋，新增 API 時依需求文件或工作項目（Jo 2026-12-04）。

### D3 專案與資料夾結構 ─ 已實作

```
Centctrl.Api/
  Features/
    <群組>/
      <功能>.cs                一支 API 一個檔案：Request、Response、Handler、端點註冊
      <功能>/                  檔案過長、或有獨立的計算邏輯時，才改成資料夾拆檔
  Shared/                      新程式的共用元件：路由群組設定、filter、回應外框、例外、DB、台鐵 client、時鐘、ID 產生、轉接介面
  CentctrlApiExtensions.cs     AddCentctrlApi()：註冊服務；MapCentctrlApi()：掛上所有端點。主程式各呼叫一次
Centctrl.Api.Tests/
  Features/<群組>/<功能>Tests.cs  與 Centctrl.Api 對應
```

- 預設一支 API 一個檔案，內含四個部分：輸入模型與檢核（D4）、輸出模型、handler（業務邏輯與 SQL，D5）、端點註冊（一行 `Map`）。新增或修改一支 API 只動一個檔案（P2、P3）。
- 拆成資料夾的時機：檔案超過約 300 行，或有不需要 DB、要單獨寫單元測試的計算邏輯（例如退票金額計算）。拆檔不改寫法，只是把同樣的四個部分分到不同檔案。
- 群組沿用 Strangler 分組的業務名稱，例如 `Requests`、`Orders`、`Tickets`、`Reports`、`Products`、`Ops`。
- 每支 API 的端點註冊是一個 static `Map(RouteGroupBuilder)` 方法，內容是一行 `MapApiPost`；回應為檔案、要直接當網址使用的 API（例如圖片的 `<img src>`）用 `MapApiGet`，請求欄位從 query string 讀（全部是字串），其餘流程相同（2026-12-16，第一支是 FileGet）。`MapCentctrlApi()` 以反射找出所有這類方法並呼叫，新增 API 不必改註冊（P3）。

### D4 輸入檢核 ─ 已實作

- 所有輸入都必須檢查（Jo 2026-12-03）：每個輸入欄位都要有規則，至少涵蓋必填、型別、長度、格式、允許值。規則寫在 `ApiSpec/` 的規格；長度取 DB 欄位長度與甲方規格中較小的值（Jo 2026-12-04）。架構測試擋下沒有檢核屬性的請求欄位。
- 單一欄位：`Shared/Validation/Rules.cs` 的屬性，一條規格規則對應一個屬性：`[Required]`、`[MaxLen]`、`[Len]`、`[AlphaNum]`、`[Digits]`、`[Between]`、`[OneOf]`、`[Code]`、`[Format]`，型別檢查 `[Date]`、`[DateTime]`。每個欄位標 `[Name("中文名稱")]`，錯誤訊息由屬性依 `ApiSpec/common/rules.md` 的樣板產生（例如「團號最多 50 字」），各 API 不寫訊息（Jo 2026-12-04）。
- 代碼（`[Code(typeof(RequestStatus))]`）的 enum 放 `Shared/Codes/`，與 `ApiSpec/common/codes.md` 同名同值。
- 規格與程式一致由測試檢查（`SpecCodeConsistencyTests`）：請求類別的欄位、名稱、必填、規則與規格相同；代碼 enum 與 `common/codes.md` 相同。
- 查詢類 API 的請求類別實作 `IQueryRequest`，處理流程在檢核前把非必填字串欄位的空字串改成 null，視同沒帶（ApiSpec/common/rules.md）。
- 數值與布林欄位用可為 null 的型別（`int?`、`bool?`）加 `[Required]`，沒帶時才會被擋下；不可為 null 的型別沒帶會變成預設值，`[Required]` 擋不住（舊版 `ordrStatus` 沒帶被當成 0 就是這個原因）。
- 跨欄位規則：DTO 實作 `IValidatableObject`。
- 執行：處理流程以 `Validator.TryValidateObject` 檢查，失敗回 400／S4000，所有訊息以「；」相接。不用 .NET 10 的 `AddValidation()`：處理流程自己讀 JSON（D2），檢核放在同一處較單純。巢狀物件與物件陣列的每個元素也逐一檢核。
- 型別錯誤（例如數字欄位傳文字）在讀 JSON 時擋下，回「{名稱}格式錯誤」，例如「需求單狀態格式錯誤」。
- 需要查 DB 的業務規則（狀態、歸屬、可訂窗口）放在 handler，在任何寫入之前執行，失敗時丟 `ApiException`。
- 規格的錯誤輸入測試：測試依 `ApiSpec/` 的規則自動產生不合格的請求，確認每條都回 400 與樣板產生的訊息。

### D5 Handler 與資料存取 ─ 已實作

- Handler 是具體類別，實作 `IApiHandler<TRequest>`（`Shared/Http/IApiHandler.cs`），由 `ApiPipeline` 從 DI 取得並呼叫。這個介面只讓共用流程能呼叫任何 handler，不為個別 handler 另建介面。不用 MediatR（v13 起改為商業授權）。
- DI：`AddCentctrlApi()` 以反射找出 `Centctrl.Api` 中名稱以 `Handler` 結尾的類別，一律註冊為 Scoped，與 `MapCentctrlApi()` 找端點的方式相同。新增 handler 不必再改註冊（P3）。不引入 Scrutor，十幾行反射就能做到（P10）。
- SQL 寫在 handler 內，用 Dapper；不另建 repository 類別。同一段查詢被兩個以上功能使用時，才移到 `Shared/`。
- 不需要 DB 的判斷（狀態能不能轉換、金額怎麼算）寫成 static 方法或不依賴 IO 的類別，放在功能資料夾內，讓單元測試直接呼叫（P5）。
- 寫 SQL 的規則：
  - `varchar` 欄位的參數明確指定 `DbType.AnsiString` 與長度，避免 Dapper 預設的 `nvarchar` 造成隱含轉型、索引失效（DB 盤點 D-03）。
  - 不用 `WITH (NOLOCK)`。
  - 狀態變更用條件式更新（`WHERE status = @expected`），並檢查影響筆數；為 0 時丟 `ApiException`（P7，DB 盤點 F-02）。
  - 不整列覆寫，只更新有變動的欄位（DB 盤點 F-03）。

### D6 交易邊界 ─ 已實作

- `Shared/Db/Db` 提供「開連線」（`OpenAsync`）與「在交易中執行」（`InTransactionAsync`）兩個方法。
- 不記錄 SQL 與參數值；未預期的例外由 `ApiPipeline` 記錄。
- 不在交易中等待外部回應。會改變台鐵狀態的流程固定分三步：交易 1 記錄「要做什麼」（含事先產生的交易序號）並 commit；呼叫台鐵；交易 2 依結果更新狀態。結果不明時保持「處理中」，交給對帳處理（OPT-010）。
- commit 成功之前，不把交易內產生的值（單號等）交給交易外的程式使用。

### D7 錯誤處理 ─ 已實作

- `Centctrl.Api` 有自己的 `ApiException` 與錯誤碼定義，錯誤碼規則與舊版相同（S 系統類、B 業務類加子碼、T 台鐵類加台鐵 msgCode）。
- 處理流程（`ApiPipeline`）處理新程式的所有例外：`ApiException` 依種類回對應的 HTTP 狀態；其他例外記錄後回 500／S5000，回應不放 `ex.Message`。
- 預期內的錯誤一律丟 `ApiException` 並指定種類與 subCode；不讓 .NET 或 DB 的例外代表呼叫端的錯（OPT-005）。
- 唯一約束衝突（SQL 錯誤 2601、2627）：由 handler 接住預期會衝突的約束，轉成規格寫的業務錯誤（例如 `RoleSave`、`UserSave`）。處理流程沒有預設轉換，沒接住的回 500。
- 未登入的 401 目前沒有 JSON 外框（`Common/Auth/AppCookieAuthenticationEvents.cs:75-79`），由主程式的 cookie 設定決定；登入相關設定移進 `Centctrl.Api` 時一併處理。

### D8 授權 ─ 已實作（呼叫端類型的分組未實作）

- 預設要登入：處理流程對每支新端點檢查登入，除非端點標了 `AllowAnonymous()`。
- 以預設登入方式（登入 cookie）明確檢查，不使用框架的預設授權政策。已確認（2026-12-04，以測試啟動主程式查得）：公司共用框架 `LionTech.AspNetCore.InApi` 把預設授權政策設為 `Basic` 驗證，處理程式是 `IgnorePermissionHandler`，未帶任何憑證的請求也會被驗證為 `CENTCTRLAP` 而通過。只寫 `RequireAuthorization()` 不指定政策，等於沒有擋。
- 主程式的預設政策在 `testing` `bb88dc3` 改為框架的 Basic 與登入 cookie 都要通過，舊端點改標 `[Authorize]`。前端網頁用的新端點只檢查登入 cookie，不要求 Basic（決定 2026-12-11）：前端帶的 `ClientSysID` 是寫死在前端程式的固定值，對瀏覽器呼叫不增加保護。給其他部門呼叫的端點是否用 Basic 見 STRANGLER Q14，框架 Basic 的檢查方式與加上它的影響見 [FRAMEWORK_BASIC_AUTH.md](FRAMEWORK_BASIC_AUTH.md)。
- 主程式的中介層順序讓新端點在登入檢查中介層之前執行，所以登入檢查放在處理流程內，不依賴中介層。
- 匿名：只在個別 endpoint 上標 `AllowAnonymous()`，並加入架構測試的匿名白名單（D13）。
- 呼叫端類型（決定 2026-12-11，未實作；做第一支給其他部門呼叫的端點時加上，現有端點都是前端網頁用）：端點在註冊時分成兩組，各自套用不同的檢查。分組依註冊決定，不依網址（取代舊 API 時網址不變）。
  - 前端網頁用：登入 cookie、跨站請求防護、權限（`RequirePermission`）與本人／同組範圍。
  - 給其他部門呼叫：檢查呼叫端系統（框架 Basic，或 API key 加 IP 限制，待 Q4、STRANGLER Q14 決定），不做跨站請求防護，權限依呼叫端系統。
  - 兩組都用共用錯誤外框，擋下時回 403 加外框。
  - 架構測試檢查每支端點剛好屬於一組或是匿名端點，並與規格「基本資訊」的「呼叫端」一致。
  - 同一個網址兩種呼叫端都在用時，拆成兩支端點。
- 資源歸屬：有本人／同部門範圍的操作（需求單取消、退票、換票、車票匯出），handler 查出單據後以 `UserAccess`（`Shared/Auth/UserAccess.cs`）的 `CanOperate` 判斷，失敗時丟 Forbidden 的 `ApiException`。規則見 `docs/PERMISSION_PLAN.md` 2.2。
- 權限（已實作，2026-12-14）：端點註冊時宣告 `.RequirePermission(...)` 或 `.LoginOnly()`，`ApiPipeline` 在登入檢查與跨站請求防護之後檢查：未登錄（AppUser 中沒有）回 403／S4031，沒有宣告的權限回 403／S4030。登入者的權限每次請求從 DB 讀一次（`UserAccess`，scoped），不放 cookie。架構測試檢查每支需要登入的端點都有宣告且與規格「權限」一致。權限定義在 `Shared/Auth/Permissions.cs`，與 `ApiSpec/common/permissions.md` 一致。規劃見 `docs/PERMISSION_PLAN.md`。
- 跨站請求防護（已實作，2026-12-07）：登入 cookie 是 `SameSite=Lax`，但前端與 API 都在 `liontravel.com` 下，同主網域其他子網域發出的請求仍會帶 cookie。需要登入的端點在登入檢查之後，拒絕 `Sec-Fetch-Site` 為 `same-site`／`cross-site` 的請求（403／S4030），以及 Content-Type 不是 `application/json` 的請求（415／S4150）；匿名端點不檢查。不用 antiforgery token：前端經自己網域的 `/api` 轉發呼叫，瀏覽器標為 `same-origin`，前端與其他主機都不必改。前提是主程式的 CORS 不開放其他子網域帶 cookie，否則 Content-Type 這道防線失效。規格見 `ApiSpec/common/envelope.md`「跨站請求防護」。
- 登入狀態改存伺服器端（進階，先不做）：現在登入資料整包加密放在 cookie，伺服器不存狀態，所以登出只是刪掉瀏覽器的 cookie，無法強制登出或撤銷已外流的 cookie；`DbPrincipalValidator` 目前一律回傳有效。決定（2026-12-07）：改用 cookie 驗證內建的 `SessionStore`（`ITicketStore`），登入資料存 Redis，cookie 只放 session 鑰匙，TTL 跟著 cookie 有效期與續期。Redis 與 DB 同樣視為必要元件，不另做連不上時的降級（基礎設施的穩定由維運負責）。讀 claims 的程式不必改。時機：延後，由使用者提出時再做（2026-12-14 決定；新版 `SerpSingleSignOn` 沿用主程式現有的 cookie）。上線前要確認 Redis 有開持久化（第 7 節 Q9）。

### D9 台鐵 client ─ 已實作（2026-12-16，`Centctrl.Api/Shared/Trh/`）

`Shared/Trh/TrhClient`，一個方法處理所有電文。`Centctrl.Api` 內所有呼叫台鐵的地方都經由它，包括前端用的 API、給其他部門的 API 與新的排程；舊程式不改，繼續用舊的 client，所屬群組替換後才改走 `TrhClient`（2026-12-16 決定）。

```csharp
Task<TrhResult<TOut>> SendAsync<TIn, TOut>(TrhCall<TIn> call, CancellationToken ct);
```

- 每個 transCode 的設定放在一張對照表：台鐵端路徑、單次逾時、總逾時、是否允許自動重試。新增一支電文只要寫 Input／Output 模型，再在對照表加一列（P3）。
- Pipeline 順序（由外到內）：
  1. 總逾時
  2. 取限流額度：經轉接介面 `ITrhRateGate`，並存期間由主程式接到舊的 `ITrhApiThrottle`，與舊程式共用額度（第 5 節）
  3. 重試：只有對照表標為可重試的電文才套用
  4. 單次逾時
  5. 加密、送出、解密

  限流等待放在單次逾時之外，避免 RECHECK N-01 的問題。
- 會改變台鐵狀態的電文不自動重試：TRH001、TRH002、TRH003、TRH005、TRH007（RECHECK N-13）。其他電文是否為唯讀，依 `docs/trh_spec/` 逐支確認後再寫進對照表。這些電文逾時時，回傳「結果不明」交給呼叫端，依 D6 進入對帳流程，不重送。
- 交易序號 `extTransactionNo`：`Shared/Trh/TrhTransactionNo` 統一產生，格式依台鐵規格（10 碼業者代碼＋8 碼日期＋9 碼時間＋9 碼亂數），時間取自注入的時鐘（D10）。
- 台鐵回傳的錯誤 `msgCode` 原樣保留在 `TrhResult` 中，由 handler 決定怎麼處理；不在 client 內丟例外。
- 限流（2026-12-16 決定）：並存期間接舊的 Redis 額度（`ITrhRateGate` 轉接到舊的 `ITrhApiThrottle`），新舊共用一份每秒額度。OPTIMIZATION_BACKLOG OPT-013 的「以 DB 預約送出時間」要等所有呼叫台鐵的地方都改走 `TrhClient` 後才能採用；在那之前改用會變成新舊兩份額度，合計超過台鐵上限。

實作的檔案：`TrhClient`（送出、重試、逾時）、`TrhMessage`／`TrhMessages`（電文設定對照表）、`TrhCrypto`（加解密）、`TrhCallLog`（呼叫紀錄）、`ITrhRateGate`（主程式的轉接在 `LionTech.InAPI.CENTCTRLAPI/Infrastructure/Throttling/TrhRateGateAdapter.cs`）、`Messages/`（各電文的輸入輸出模型）。API 轉換台鐵錯誤用 `TrhResultExtensions.EnsureSuccess`：台鐵業務錯誤 422／T＋台鐵代碼，沒有取得回應 503／S5030（`ApiSpec/common/envelope.md`）。

可重試的失敗：逾時、連線失敗、WAF 拒絕、S00450、HTTP 非 2xx。台鐵的業務錯誤與回應無法解析不重試。

舊程式的 `ApiClientHelper` 另有兩個處理：送出前把請求中的 `extTxTime` 往前調 10 秒，2026-12-24 確認已不需要，新 client 不加入（`docs/QUESTIONS_FOR_PREV_ENGINEER.md` Q-01）；解密後把字串 `"true"`／`"false"` 換成布林值，新 client 還沒有，加入用到的電文時再決定是否沿用。

已加入的電文：TRH009 查詢餘座（唯讀，重試 1 次）、TRH101 傳入行程資料（產品提案送審，會在台鐵建立申請單，不重試，總逾時 30 秒，2026-12-21）。

2026-12-28 加入 TRH004、TRH005（退票試算、確認）、TRH006、TRH007（換票試算、確認）、TRH008（查詢訂單）。確認不重試，總逾時 20 秒；其餘唯讀，重試 1 次，總逾時 15 秒。紀錄遮罩 `customerId`、`qrCode`。

退票與換票的部分成功與結果不明（2026-12-28 使用者決定），實作在 `Features/Tickets/TicketOperations`：

- 去回程多半是台鐵的兩筆訂單（本機 2518 組中 2328 組），逐張送出，每張成功就立即寫入。後一張失敗時回錯誤並寫明兩段的結果，再送一次只處理剩下的已取票車票。
- 送出後沒有回應時立即以 TRH008 查證；仍不明就回 503。`ApiCallLog` 以 `refType = 'Ticket'`、`refNo` 為票號記錄，下次送出前先查這張票有沒有狀態為已送出、結果不明的退票或換票，或狀態為成功但車票仍是已取票的，有就先查證。
- 換票後台鐵給新的座位識別碼與票號（本機 185 筆都是），TRH008 沒有指回舊票的欄位，所以以原票種相同、票號不在我們資料中的座位辨認，剛好一張才採用。
- 同一張需求單的退換票以 applock 排隊（`Shared/Db/AppLock`，ProductSubmit 共用）。
- 期限取要處理的車票中最早的，只剩回程票也能系統退票與換票。

電子車票的繪製由主程式轉接（`ITicketPdfRenderer`，`TicketPdfRendererAdapter`）：PdfSharp 的字型設定整個行程只能有一份，新舊版不能各自設定。

台鐵 SFTP（2026-12-21）：產品提案送審前要把圖片上傳到台鐵的 req 路徑。`Shared/Trh/TrhSftp`（介面 `ITrhSftp`，SSH.NET），設定沿用主程式的 `TRHSftp` 區段，台鐵端已有同名檔案時覆蓋，失敗時不重試。測試以 `FakeSftp` 取代。

#### 外部系統的轉換邊界（2026-12-29 決定）

作用等同 Anti-Corruption Layer，不另建一層（P10）。

- 台鐵與 SERP 的型別不出現在 API 回應中，回應一律用該 API 自己的型別。
- 台鐵電文的日期與日期時間格式只寫在 `Shared/Trh/TrhFormat`。來源 IP 用 `Shared/Http/ClientIp`（IPv4 對應的 IPv6 轉回 IPv4、最多 30 字）；它也用於寫入資料表的 `creatorIp`，所以不放在 `Shared/Trh`。
- 電文內容的轉換留在使用它的功能內。同一支電文有第二個功能要用時，才抽出共用轉換並改用自己的型別。TRH001～TRH003 會由訂票排程與其他部門的建單、確認 API 共用，取代訂票核心時集中成一份轉換。
- 舊資料表不做隔離，直接以 SQL 讀寫：收尾後它們仍是新程式的表。狀態代碼用 `Shared/Codes`，共用的查詢條件用 `Shared/Db`。

#### 呼叫紀錄（2026-12-16 決定）

寫進既有的 `ApiCallLog`，不另建新表；擴充欄位並改變新程式的寫法。舊程式照舊在呼叫結束後寫一筆，不受影響。

寫法：

1. 送出前：INSERT 一筆，`status` 為已記錄，寫入失敗就不送出。
2. 限流放行、實際送出時：更新 `status` 為已送出，記 `sentAt`。
3. 收到回應或逾時：更新 `status`、`responseAt`、`apiSuccess`、`msgCode`、遮罩後的回應內容。逾時或無法判斷結果時 `status` 為結果不明，交給對帳以 `extOrderNo` 呼叫 TRH008 查證。

每次實際送出（含重試）各一筆，同一個呼叫的各筆共用同一個 `extTransactionNo`，以 `attemptNo` 區分第幾次。限流 Dashboard 以筆數計算呼叫次數，新程式的紀錄因此等於實際送出次數。

`status` 分成「已記錄」與「已送出」：中斷時停在已記錄的可以直接重送；停在已送出的可能已送達台鐵，一定要查證。

欄位：

| 欄位 | 現況 | 變更 | 新程式寫入的內容 |
|---|---|---|---|
| `requestAt` | datetime，不可 null。舊程式為建立紀錄的時間（加密、限流排隊與重試之前） | 不變 | 寫入這筆紀錄的時間（排隊之前） |
| `sentAt` | 沒有 | 新增 datetime2(3)，可 null | 限流放行、實際送出的時間。與 `requestAt` 相減為排隊時間 |
| `responseAt` | datetime，不可 null。舊程式為所有重試結束、取得最後結果的時間 | 改為可 null | 這次送出收到回應或逾時的時間。與 `sentAt` 相減為台鐵回應時間 |
| `status` | 沒有 | 新增 tinyint，可 null（舊程式寫的為 null） | 0 已記錄（還沒送出；等限流額度逾時也停在這裡）、1 已送出、2 成功、3 台鐵回錯誤（msgCode 不是 000000，含 S00450；或 WAF 拒絕）、4 結果不明（送出後逾時、連線中斷、回應無法解析）、5 已查證 |
| `attemptNo` | 沒有 | 新增 int，可 null | 第幾次送出，從 1 起算 |
| `extTransactionNo` | 沒有，只在 `requestJson` 內 | 新增 varchar(36)，可 null | 送出的交易序號 |
| `extOrderNo` | 沒有，只在 `requestJson` 內 | 新增 varchar(36)，可 null | 送出的外部訂單編號 |
| `refType`、`refNo` | 沒有 | 新增，可 null | 所屬業務單據，例如 `Request`／需求單號 |
| `apiSuccess` | bit，可 null | 不變 | 有結果時寫 1／0；送出中為 null |
| `retryCount` | 舊程式為該呼叫的重試次數 | 不變 | null（改以 `attemptNo` 表示） |
| `requestJson`、`responseJson` | 明文，含旅客個資 | 不變 | 遮罩個資後的內容 |
| `encryptedBody`、`encryptedKey`、`requestIv`、`responseIv`、`tag`、`encryptResponse` | 送給台鐵的密文與金鑰 | 不變 | 不寫 |

索引：`extTransactionNo`、`extOrderNo`；`status IN (1, 4)` 的篩選索引，供對帳掃描。

結構變更以 `Centctrl.Api/Database/` 的腳本加上（D14）；只新增可 null 的欄位、放寬 `responseAt`，舊程式的寫入不會失敗。

送出中的紀錄 `apiSuccess` 為 null，限流 Dashboard 會暫時算成未成功，有結果後即正確。Dashboard 以 `requestAt` 分組，新程式的紀錄包含排隊時間，與實際送出時間（`sentAt`）可能差數秒。

### D10 時間 ─ 已定

- 所有取得目前時間的地方都注入 `TimeProvider`，不直接用 `DateTime.Now`。測試使用 `Microsoft.Extensions.TimeProvider.Testing` 的 `FakeTimeProvider`（P4）。
- 寫入 DB 的時間由程式產生並以參數傳入，不用 SQL 的 `GETDATE()`（DB 盤點 K-01）。
- 一律用台灣時間（UTC+8），與舊程式寫入的時間一致（2026-12-03 定案）。`TimeProvider` 取得的時間轉成台灣時間後使用；DB 欄位維持 `datetime`，不存時區。

### D11 冪等 ─ 已實作（2026-12-21，RequestCreate）

- 呼叫端看到的規則寫在 `ApiSpec/common/envelope.md`「重複送出防護」；規格「基本資訊」寫「重複送出防護｜需要」的 API 才套用，架構測試檢查規格與端點一致。
- 端點宣告 `.WithIdempotency()`。`ApiPipeline` 在權限檢查之後檢查 `Idempotency-Key`（UUID），讀請求內容時記下摘要（欄位依名稱排序後的 SHA-256）。
- handler 以 `Idempotency.RunAsync` 執行寫入：查紀錄（`UPDLOCK, HOLDLOCK`）、執行、寫紀錄在同一個交易內，同時送達的請求依序處理；唯一約束 `UX_IdempotencyKey` 是最後一道防線（P7）。只記錄成功的請求，保留 48 小時，過期紀錄在建立紀錄的交易提交後分批刪除。
- 紀錄表 `IdempotencyKey`，腳本 `Centctrl.Api/Database/202612211207_create_IdempotencyKey.sql`。
- 寫入要呼叫外部服務、不能放進交易時（ProductSubmit 要上傳 SFTP、呼叫 TRH101），改用 `TryReplayAsync`（先查紀錄）與 `RecordAsync`（成功後記錄）。同一筆資料的並行請求由 handler 以 applock 排隊，取得鎖後再查一次紀錄（2026-12-21）。
- 套用的 API：RequestCreate、ProductSave、ProductSubmit、ProductCopy。

### D12 追蹤 ─ 提議

- 使用 `HttpContext.TraceIdentifier`，與回應外框的 `traceId` 相同。
- 新程式寫的每一筆 log、呼叫紀錄、觸發的 job 都帶這個值。

### D13 測試 ─ 已實作

測試專案 `Centctrl.Api.Tests`（xUnit）。黑箱測試需要啟動整個應用程式，並存期間參考舊主程式專案；收尾後改參考 `Centctrl.Api`。

| 層 | 對象 | 做法 | 涵蓋要求 |
|---|---|---|---|
| 單元測試 | Request 檢核、不需要 DB 的業務判斷、`TrhClient` 的重試／逾時／限流順序、`TrhTransactionNo`、根路由群組的 filter | 直接呼叫。`TrhClient` 用假的 `HttpMessageHandler` 與假的 `ITrhRateGate`，時間用 `FakeTimeProvider` | 每條檢核規則各有通過與不通過的案例；每個錯誤碼、每個分支各有案例 |
| 黑箱測試 | 每支新 API | `WebApplicationFactory` 啟動整個應用程式，打 HTTP；DB 用本機 SQL Server 容器；台鐵用程式內的假 `HttpMessageHandler`（不需另外啟動服務）；登入用測試專用的 authentication handler | 正常流程、輸入錯誤、未登入、無權限、台鐵業務錯誤、台鐵逾時；會改變狀態的 API 加上重複送出與並發；前端用的端點，回應欄位與 API 規格逐欄比對 |
| 架構測試 | `Centctrl.Api` 組件 | 以反射檢查 | 所有匿名端點都在白名單內；實際呼叫每支需要登入的端點，未登入回 401，宣告了權限的以沒有任何權限的測試使用者呼叫回 403／S4030（新增 API 自動納入，不靠逐支撰寫）；所有新端點都經過共用處理流程 `ApiPipeline`（登入、檢核、例外；直接用 MapPost 等方式註冊的端點會被擋下）；每支 API 都有規格檔；每個 Request 類別的每個屬性至少有一個檢核屬性（所有輸入必須檢查）；`Features` 下各功能的類別不參考其他功能的類別，只能參考 `Shared`（P1） |

- 黑箱測試標 `[Trait("Category", "Integration")]`。需要 DB 容器的測試因此可以分開跑：CI 沒有 DB 時以 `dotnet test --filter "Category!=Integration"` 只跑單元測試與架構測試。
- CI 沒有執行測試的步驟（建置 #20261203.4 的步驟只有 checkout、產生 Dockerfile、建置並推送映像），路徑以 `Tests.csproj` 結尾的專案也不會被 restore。測試專案名稱必須以 `Tests.csproj` 結尾，才不會被帶進映像建置。測試在本機執行。CI 不跑測試，多人協作時測試沒有強制力，要請維護 Pipelines 的人在建置映像前加上 `dotnet test --filter "Category!=Integration"`，失敗就不建置（Q7）；在那之前，推送前必須在本機跑過單元測試與架構測試。
- `.sln`：兩個新專案都不加入。CI 不使用 `.sln`（建置 #20261203.4），`Centctrl.Api` 經主程式的專案參考一起建置（Jo 2026-12-04）。
- 不引入 mock 套件。可替換的只有邊界（時間、台鐵 HTTP、限流轉接、DB 連線），用手寫的假物件即可（P10）。
- 黑箱測試的 DB：測試專用資料庫 `CentctrlTest`，與開發用的 `Centctrl` 在同一個 SQL Server。每次執行測試前由 `db/test-db.sh` 重建，只有結構（dump 的建表腳本、sequence、`db/patches/`），沒有資料；各測試類別自建所需資料，開始前與結束後清除（Jo 2026-12-04）。
- 黑箱測試與 STRANGLER 6.1「錄下舊版行為」共用同一套框架：同一組測試可以對舊實作跑。舊程式自己發 HTTP 呼叫台鐵，錄舊版行為時台鐵改用 `trh_mock`。

### D14 資料表變更 ─ 已實作

- 新程式需要的新表（冪等紀錄、台鐵呼叫紀錄、外部操作紀錄）一定要有 DDL 腳本，並進 repo（OPT-007）。
- 正式區的結構變更由提交單子附上 SQL，交 DBA 執行（2026-12-03 定案）。
- 腳本放在 repo 的 `Centctrl.Api/Database/`，以建立時間命名（`yyyyMMddHHmm_描述.sql`，例如 `202612101530_create_IdempotencyKey.sql`）。多人在不同分支同時新增也不會撞號，依檔名排序就是建立順序。
- 每支腳本都可重複執行（先檢查物件是否存在），DBA 重跑或順序有差都不會出錯。
- 腳本一旦附在單子上送給 DBA，或已在本機以外的環境執行過，就不再修改，修正一律寫新的一支；送出之前（還在開發、review 中）可以直接改。
- 送出的檔案由工作區的 `db/release/make_release.py` 產生：把腳本依檔名順序合併成一支，檔頭列出每支腳本內容的 SHA-256。產出檔留在 `db/release/`，就是送出的紀錄；用法見 `db/DB_GUIDE.md`「交給 DBA 的合併腳本」。目前沒有自動檢查擋下對已送出腳本的修改，改腳本前先比對 `db/release/` 中是否已有它，已有就寫新的一支（連註解也不改，否則 SHA-256 對不上）。
- 不引入 DbUp：正式區由 DBA 手動執行，自動套用工具只會用在本機（P10）。本機依檔名順序套用。

新表的設計（2026-12-04 定案；現有的表不改主鍵與外鍵，維持原樣）：

- 主鍵：每張表有 `BIGINT IDENTITY` 的 id，作為主鍵與叢集索引。內部操作與新表之間的外鍵都用 id。
- 業務上的唯一性另加唯一約束（例如業務單號、冪等鍵）。id 只保證每一列不同，不保證業務資料不重複。可為 NULL 的欄位不用唯一約束（SQL Server 只允許一筆 NULL），改用篩選的唯一索引 `CREATE UNIQUE INDEX ... WHERE <欄位> IS NOT NULL`。寫入重複時 DB 回錯誤 2627／2601，程式接住後轉成對應的結果（例如冪等鍵重複時回上次的結果），不回 500。
- 外鍵欄位都建索引（SQL Server 不會自動建）。幾乎都依父表讀取全部子資料的子表，可依查詢模式把叢集索引改為「父表 id＋自己的 id」。
- 新表參照現有的表時，用現有表的主鍵（例如 `reqOrdrNo`），型別與長度與現有表完全相同，避免聯結時轉型而用不到索引。
- id 不對外輸出：API 進出一律用業務單號，需要對外識別而沒有業務單號時，另產生隨機的公開編號。
- 不依賴 id 連續或用 id 表示順序：交易回滾、重啟都會跳號，排序用時間或業務欄位。
- 例外：純關聯表（多對多的中間表）用兩個外鍵組成複合主鍵，不另加 id。

索引（新表與現有表都適用；現有表加索引也依上面的腳本規則送 DBA）：

- 每個索引都要對應實際的查詢條件或排序，在腳本註解寫明給哪個查詢用。不為「可能會用到」加索引。
- 代價在寫入：新增一筆或修改到索引欄位時，相關索引都要更新，也多佔空間。查詢多、寫入少的表可以多加；寫入頻繁的表（例如紀錄表）從嚴。
- 不建重複的索引：已有 (A, B) 時，(A) 通常多餘。查詢需要更多欄位時，優先在既有索引加 `INCLUDE`，不另建前綴相同的新索引。
- 加之前與加之後用 `SET STATISTICS IO ON` 量邏輯讀取頁數，確認有效果，量測結果記在 `docs/LEGACY_SQL_REVIEW.md` 或該 API 的檢查紀錄。正式區可用 `sys.dm_db_index_usage_stats` 找出從未使用的索引。

### D15 設定與機密 ─ 部分實作（DB 與台鐵設定在啟動時檢查；機密由環境變數注入未做）

- 新程式的設定用 Options 類別綁定，加上 `ValidateDataAnnotations()` 與 `ValidateOnStart()`，設定有誤時啟動就失敗（OPT-011）。
- 新程式不在 `appsettings.json` 放機密值，只放鍵名；值由環境變數注入。

### D16 排程 ─ 已定（2026-12-17），未實作

新 job 由新程式自己管理排程，不經外部排程器：job 定義在程式碼，設定與執行紀錄存 DB，以 DB 租約保證同一個 job 同時只有一個執行，前端系統管理頁可改設定、手動執行與查紀錄。舊 job 照舊執行，所屬群組取代時改寫成新 job，同一次發版刪除舊 job。完整設計見 [SCHEDULER_DESIGN.md](SCHEDULER_DESIGN.md)，做排程或新 job 前先讀。

### D17 註解 ─ 已定（2026-12-24）

適用 `Centctrl.Api`、`Centctrl.Api.Tests` 與主程式中的轉接類別（第 5 節），含 SQL 腳本。

- 寫程式碼看不出來的事：為什麼這樣做、業務規則與計算方式（D2）、外部系統的限制、不這樣做會發生什麼。例如「TRH101 不重試（會在台鐵建立申請單）」。
- 不重述程式在做什麼。能用命名、型別或測試表達的，就不寫註解。
- 註解本身要能看懂，只引用公司 repo 內的檔案（例如 `ApiSpec/common/types.md`）。不引用工作區的文件（本文件、`LEGACY_SQL_REVIEW.md` 等）與其編號（D9、N-01），只有公司 repo 的人查不到；改為直接寫出原因。
- 不寫決策日期與決策者，只寫原因。決策紀錄留在工作區文件。程式行為本身用到的日期（例如舊版停用日）照寫。
- 不寫讀取頁數、是否用到某個索引這類執行效能的描述，程式與測試都不會驗證，過時了也不會發現；量測記在 `LEGACY_SQL_REVIEW.md`。SQL 為了效能採用特別的寫法時，寫那個寫法的原因（例如「員編轉成 varchar 再聯結，型別才會與 `opagm20.stfn_stfn` 相同」）。索引腳本寫明給哪個查詢用（D14）。
- 只在舊版仍影響這段程式時才提舊版，並寫出影響是什麼，例如共用同一張表、流水號、登入 cookie，或並存期間舊程式會讀這個欄位。不寫「與舊版相同」或舊版原本怎麼做；測試除外：同一組測試也對舊版執行，可以寫明舊版的行為與新舊差異。
- 改程式時一併檢查相關的註解，不再正確的就改掉或刪除。

---

## 4. 新增一支 API 的步驟

以一般內部 API 為例。

1. 在 `Centctrl.Api/Features/<群組>/` 建 `<功能>.cs` 一個檔案。
2. Request 寫檢核屬性；跨欄位規則實作 `IValidatableObject`。
3. Handler 寫業務邏輯與 SQL；不需要 DB 的判斷抽成 static 方法。
4. Endpoint 寫路由與授權宣告，呼叫 handler，回傳資料（由 filter 包成 `ApiResult`）。
5. 在 `Centctrl.Api.Tests` 寫單元測試（檢核、業務判斷）與黑箱測試。
6. 不必改 DI 註冊、端點註冊或主程式；架構測試會檢查匿名白名單與路由群組。

台鐵電文：寫 Input／Output 模型，在 `TrhClient` 對照表加一列，格式轉換依 D9「外部系統的轉換邊界」，並在單元測試中加上該電文的重試設定案例。

取代舊 API 時，依 [REPLACE_LEGACY_API.md](REPLACE_LEGACY_API.md) 進行。

---

## 5. 並存期間的轉接

`Centctrl.Api` 定義介面，主程式寫實作並在組裝時註冊。轉接類別放在主程式，收尾時刪除。

| 共用的東西 | `Centctrl.Api` 定義 | 主程式的轉接 | 為什麼不能各自一份 |
|---|---|---|---|
| 台鐵每秒額度 | `ITrhRateGate` | 呼叫舊的 `ITrhApiThrottle` | 兩份額度加總會超過台鐵上限 |
| 登入 cookie | 無；新程式只讀 claims | 沿用主程式現有的 cookie 與 SSO 設定 | 同一個網域只能有一套登入 cookie |
| 喚醒訂票排程 | `IBookingTrigger` | `BookingTriggerAdapter` 寫入舊的 `IJobTriggerQueue` | 訂票排程還是舊程式，新版建單要與舊版一樣喚醒它 |
| 電子車票繪製 | `ITicketPdfRenderer` | `TicketPdfRendererAdapter` | PdfSharp 的字型設定整個行程只能有一份 |
| 組裝 | `AddCentctrlApi()`、`MapCentctrlApi()` | `Program.cs` 各呼叫一次，並註冊上面的轉接類別 | ─ |

---

## 6. 收尾

全部群組取代完後（STRANGLER 5.2）：

1. 主程式的組裝（認證、CORS、middleware、DI）移進 `Centctrl.Api`，`Centctrl.Api` 成為主程式。
2. `ITrhRateGate` 改由新程式自己的限流實作提供；登入 cookie 與 SSO 設定移進 `Centctrl.Api`。
3. 刪除舊專案、轉接類別與舊測試專案。
4. 黑箱測試改參考 `Centctrl.Api` 後全部重跑。

---

## 7. 待決定事項

編號沿用原本的，已定案的已寫進各決策。

| # | 問題 | 影響 |
|---|---|---|
| Q4 | 其他部門的系統呼叫新端點時用什麼驗證？各端點的呼叫者是哪些系統？（STRANGLER Q1、Q2） | D8 |
| Q7 | 能否請維護 Pipelines 的人在建置映像前加一步 `dotnet test --filter "Category!=Integration"`（只跑不需要 DB 的測試），失敗就不建置？ | D13、D14（測試的強制力） |
| Q9 | 正式區與測試區的 Redis（`redis-centctrl`）有沒有開持久化？沒開的話，Redis 重啟或升級時所有登入會失效 | D8 |
| Q14 | 請維運把 Pod 的存活檢查設為新程式的排程存活檢查端點（k8s 的部署設定不在 repo 內，現行是否有存活檢查、指向哪裡要問維運） | D16 |
