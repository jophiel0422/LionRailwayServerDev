# 新舊版比較：架構，以及 QueryRequestList、QueryRequestDetails

比較範圍是新舊架構，以及目前已由新版取代的兩支 API：

| API | 用途 | 新版 | 舊版（原路徑，停用期限 2027-01-31） |
|---|---|---|---|
| RequestList（原 QueryRequestList） | 查詢需求單列表 | `/api/v2/request/list` | `/api/Request/QueryRequestList` |
| RequestDetail（原 QueryRequestDetails） | 查詢需求單明細 | `/api/v2/request/detail` | `/api/Request/QueryRequestDetails` |

舊版在主程式 `LionTech.InAPI.CENTCTRLAPI`，新版在獨立專案 `Centctrl.Api`，由主程式掛載。

## 1. 程式規模

| API | 舊版 | 新版 |
|---|---|---|
| QueryRequestList | 8 個檔、522 行 | 1 個檔、207 行 |
| QueryRequestDetails | 8 個檔、746 行 | 1 個檔、200 行 |
| 合計 | 16 個檔、1268 行 | 2 個檔、407 行 |

舊版每支 API 的 8 個檔：controller action、請求 DTO、data model、回應 DTO、service 介面與實作、repository 介面與實作。

新版每支 API 一個檔（`Centctrl.Api/Features/Requests/<API名稱>.cs`），內含請求類別與檢核、SQL、組回應。兩支共用 `Centctrl.Api/Shared` 的元件（13 個檔、494 行）：處理流程、輸入檢核、DB 連線、代碼、台灣時間、登入者。共用元件寫一次，之後每支 API 都用。

## 2. 加第二支 API 時動到哪些地方

新版加 QueryRequestDetails（commit `d990e16`）只有新增，沒有修改既有的共用元件與測試基礎：

| 類別 | 內容 |
|---|---|
| 規格 | 新增 `ApiSpec/Requests/QueryRequestDetails.md`；`API_LIST.md` 加一列；`common/codes.md` 加 3 個代碼 |
| 程式 | 新增 `QueryRequestDetails.cs`；新增 3 個代碼（`RequestLegStatus`、`PassengerType`、`TrainClass`）與兩支 API 共用的座位狀態條件 `TicketSeatSql.cs` |
| 測試 | 新增測試資料、黑箱測試、單元測試 3 個檔；規格比對、測試 DB、登入模擬等測試基礎直接沿用 |
| 端點註冊 | 不用改：端點與 handler 以反射自動註冊 |
| 舊程式 | 不修改；舊版的停用標頭由主程式掛的中介層依新版宣告加上 |

舊版的結構下，每支 API 新增 8 個檔，並修改共用的 `RequestController` 建構子加入 service。目前 `RequestController` 注入 5 個 service，執行其中任一支 API 時 5 個都要能建立。

## 3. 架構

| 項目 | 舊版 | 新版 |
|---|---|---|
| 資料流 | 請求 DTO → data model → repository → 回應 DTO，欄位在三種物件之間逐一搬移 | 請求 → handler（SQL 與組回應）→ 回應 |
| 共用流程 | 公司框架：MVC controller、授權 filter、`ApiResult` | `Shared/Http/ApiPipeline`：登入檢查、讀 JSON、檢核、包回應外框、錯誤轉換 |
| 登入檢查 | 依公司框架；框架預設授權政策對所有請求放行，靠每個 controller 自行限制 | 共用流程以登入 cookie 檢查，所有新 API 都經過；架構測試擋下繞過共用流程的端點 |
| 輸入檢核 | 個別 DTO 屬性，訊息各自撰寫 | 共用檢核屬性（`Shared/Validation/Rules.cs`），一條規格規則對應一個屬性，訊息依樣板產生 |
| 規格 | 程式與測試沒有依規格比對的機制 | `ApiSpec/` 的規格檔；測試解析規格，比對請求檢核、錯誤訊息與實際回應 |
| 代碼 | 數字直接寫在程式中 | `ApiSpec/common/codes.md` 的每個代碼都有對應的列舉，測試檢查兩邊一致 |
| 測試 | 無 | 黑箱測試（打 HTTP、真實 DB）、單元測試、規格自我檢查、規格與程式一致檢查 |
| 測試資料庫 | 無 | 測試專用 `CentctrlTest`，每次測試前重建，只有結構，並套用 `Centctrl.Api/Database/` 的腳本 |
| 結構變更 | 無固定做法 | 腳本放 `Centctrl.Api/Database/`，可重複執行，正式區送 DBA（NEW_ARCHITECTURE D14） |

### 依賴

| 依賴 | 舊版 | 新版 |
|---|---|---|
| ASP.NET Core | MVC（`ControllerBase`、`[ApiController]`） | Minimal API（`MapPost`） |
| Dapper、SqlClient | 用 | 用 |
| `LionTech.Utility` | 用 `Security.Decrypt` 解密連線字串（`DbConnectionFactory`） | 用 `Security.Decrypt` 解密連線字串（`Shared/Db/Db.cs`） |
| 公司框架 `LionTech.AspNetCore.InApi` | 主程式以 `AddInApiFramework()`、`UseInApiMiddleware()` 套用；授權另以全域 `AuthorizeFilter` 加上 | 不參考 |
| 專案內共用元件 | `RepositoryBase`、`IDbConnectionFactory`、`DynamicParametersBuilder`、`PageRequest`、`ApiResult`、`ICurrentUser` | `Centctrl.Api/Shared` 內的元件，不參考舊程式的類別 |
| handler 注入 | 經由 `RequestController` 的 5 個 service | QueryRequestList：`Db`、`CurrentUser`、`TaiwanTime`；QueryRequestDetails：`Db`、`TaiwanTime` |
| 登入 | 主程式的登入 cookie | 主程式的登入 cookie（`/api/Common/SerpSingleSignOn` 發出），只讀登入結果（員編、組別） |

新程式掛載在舊主程式：主程式在 `Program.cs` 呼叫 `AddCentctrlApi()`、`MapCentctrlApi()`，是舊程式依賴新程式。

## 4. 資料存取與效能

新版的 SQL 依規格、業務規則與資料表結構重新設計，不沿用舊版 SQL。詳細的問題清單與量測見 `docs/LEGACY_SQL_REVIEW.md`。

| 項目 | 舊版 | 新版 |
|---|---|---|
| QueryRequestList 查詢方式 | 總筆數與當頁各一支查詢，兩支都先聯結行程、申請人、編輯人再篩選排序 | 總筆數與挑出當頁只讀 `Request`；當頁確定後才聯結其他表 |
| QueryRequestDetails 查詢方式 | 4 支查詢，各開一條連線、依序執行 | 一條連線、一次往返 |
| 索引 | `Request` 只有主鍵，列表每次讀整張表再排序 | 新增 `Request` 依建立時間、依申請人＋建立時間，`RequestLeg` 依乘車日的索引 |
| 排序 | 只依建立時間，同時建立的需求單翻頁順序不固定 | 建立時間相同時依需求單號 |

本機開發 DB 的邏輯讀取頁數（越少越好）：

| 情境 | 舊版 | 新版 |
|---|---|---|
| QueryRequestList，不帶條件，每頁 10 筆 | 399 | 87 |
| QueryRequestList，不帶條件，每頁 100 筆 | 2893 | 307 |
| QueryRequestList，依員編 | 29 | 4 |
| QueryRequestList，依乘車日（總共 106 筆符合） | 699 | 562 |
| QueryRequestList，依姓名 | 3409 | 2460 |
| QueryRequestDetails，一張有訂單的去回程需求單 | 617 | 318 |

## 5. 測試

| 項目 | 舊版 | 新版 |
|---|---|---|
| 測試 | 無 | 每支 API 有測試資料、黑箱測試、單元測試各一個檔（兩支合計 6 個檔、1141 行） |
| 執行 | — | `./test-local.sh`，目前全部 317 個測試通過 |
| 舊版基準 | — | 同一組黑箱測試也對舊版（原路徑）執行，作為比對基準 |

## 6. 優缺點

### 新版

優點：

- 新增一支 API 只新增檔案，不修改共用元件與既有 API。
- 修改一支 API 只動一個程式檔，沒有三層物件互轉。
- 規格可驗證：規格寫錯、程式與規格不一致、回應不符規格，測試都會失敗。
- 每個輸入都有檢核，訊息由同一套樣板產生，兩支 API 一致。
- SQL 以真實 DB 測試，寫錯測得出來；測試在專用資料庫執行，不影響開發資料。
- 舊版 SQL 的效能問題與競態情況在取代時逐項檢查、記錄並處理。
- 除基本元件外只依賴一個解密方法與登入結果，舊程式移除時只需接手登入。

限制：

- 黑箱測試需要可用的 SQL Server；在 CI 執行時，CI 環境也要有 DB，否則只能跑不需要 DB 的測試。

### 舊版

缺點：

- 每支 API 分散在 8 個檔，欄位在三種物件之間逐一搬移。
- 新增一支 API 要新增 8 個檔，並修改共用的 controller 建構子；同一個 controller 的 API 綁在一起，其中一個 service 無法建立，其他 API 也會失敗。
- 輸入檢核不完整，錯誤訊息格式不一致。
- 程式與測試沒有依規格比對的機制，沒有測試。
- 列表查詢沒有可用的索引；明細查詢一次請求開 4 條連線。
- 依賴公司框架的授權，框架預設對所有請求放行。
