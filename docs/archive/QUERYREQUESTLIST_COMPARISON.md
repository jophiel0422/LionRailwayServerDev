# QueryRequestList 新舊版比較

比較範圍只有查詢需求單列表 `POST /api/Request/QueryRequestList`。舊版目前在 `/api/Deprecated/Request/QueryRequestList`，新版接手原路徑。

## 1. 架構

| 項目 | 舊版 | 新版 |
|---|---|---|
| 位置 | 主程式 `LionTech.InAPI.CENTCTRLAPI` | 獨立專案 `Centctrl.Api`，由主程式掛載 |
| 檔案 | 8 個：controller、請求 DTO、data model、回應 DTO、service 介面與實作、repository 介面與實作 | 1 個程式檔 `Features/Requests/QueryRequestList.cs` |
| 程式行數 | 522 行 | 197 行 |
| 資料流 | 請求 DTO → 轉成 data model → repository → 轉回回應 DTO | 請求 → handler（SQL 與組回應）→ 回應 |
| 共用流程 | 公司框架：MVC controller、授權 filter、`ApiResult` | `Shared/Http/ApiPipeline`：登入檢查、讀 JSON、檢核、包回應外框、錯誤轉換 |
| 登入檢查 | 依公司框架；框架預設授權政策對所有請求放行，靠每個 controller 自行限制 | 共用流程以登入 cookie 檢查，所有新 API 都經過；架構測試擋下繞過共用流程的端點 |
| 輸入檢核 | 個別 DTO 屬性，訊息各自撰寫 | 共用檢核屬性（`Shared/Validation/Rules.cs`），一條規格規則對應一個屬性，訊息依樣板產生 |
| 規格 | 程式與測試沒有依規格比對的機制 | `ApiSpec/Requests/QueryRequestList.md`，後端測試解析並比對請求檢核、錯誤訊息與實際回應 |
| 測試 | 無 | 黑箱測試（打 HTTP、真實 DB）、單元測試、規格自我檢查、規格與程式一致檢查 |
| 測試資料庫 | 無 | 測試專用 `CentctrlTest`，每次測試前重建，只有結構 |

### 依賴

只列 QueryRequestList 執行時用到的部分。

| 依賴 | 舊版 | 新版 |
|---|---|---|
| ASP.NET Core | MVC（`ControllerBase`、`[ApiController]`） | Minimal API（`MapPost`） |
| Dapper、SqlClient | 用 | 用 |
| `LionTech.Utility` | 用 `Security.Decrypt` 解密連線字串（`DbConnectionFactory`） | 用 `Security.Decrypt` 解密連線字串（`Shared/Db/Db.cs`） |
| 公司框架 `LionTech.AspNetCore.InApi` | 主程式以 `AddInApiFramework()`、`UseInApiMiddleware()` 套用；授權另以全域 `AuthorizeFilter` 加上 | 不參考 |
| 同一個 controller 的其他 API | `RequestController` 建構子注入 5 個 service，QueryRequestList 執行時其他 4 個 service 也要能建立 | 無，handler 只注入自己用到的 `Db`、`CurrentUser`、`TaiwanTime` |
| 專案內共用元件 | `RepositoryBase`（分頁查詢）、`IDbConnectionFactory`、`DynamicParametersBuilder`、`PageRequest`、`ApiResult`、`ICurrentUser` | `Centctrl.Api/Shared` 內的元件，不參考舊程式的類別 |
| 登入 | 主程式的登入 cookie | 主程式的登入 cookie（`/api/Common/SerpSingleSignOn` 發出），只讀登入結果（員編、組別） |

新程式掛載在舊主程式：主程式在 `Program.cs` 呼叫 `AddCentctrlApi()`、`MapCentctrlApi()`，是舊程式依賴新程式。

## 2. 優缺點

### 新版

優點：

- 新增一支 API：程式只新增一個檔案，不用修改既有程式，端點與 handler 自動註冊；另外新增規格檔、在 `API_LIST.md` 加一列。
- 修改一支 API：程式只動一個檔案，沒有三層物件互轉。
- 規格可驗證：規格寫錯、程式與規格不一致、回應不符規格，測試都會失敗。
- 每個輸入都有檢核，訊息由同一套樣板產生，所有 API 一致。
- 查詢與寫入的邏輯以真實 DB 測試，SQL 寫錯測得出來；測試在專用資料庫執行，不影響開發資料。
- 除基本元件外只依賴一個解密方法與登入結果，舊程式移除時只需接手登入。

缺點：無。

前提：黑箱測試需要可用的 SQL Server；在 CI 執行時，CI 環境也要有 DB，否則只能跑不需要 DB 的測試。

### 舊版

優點：無。service 與 repository 有介面，但這支 API 的邏輯在 SQL，以假實作替換無法測到 SQL，實際上也沒有測試。

缺點：

- 一支 API 分散在 8 個檔，欄位在三種物件之間逐一搬移。
- 新增一支 API 要新增 8 個檔案（請求 DTO、data model、回應 DTO、service 介面與實作、repository 介面與實作、controller action），並修改共用的 controller 建構子。
- 同一個 controller 的 API 綁在一起：`RequestController` 注入 5 個 service，其中任一個無法建立，QueryRequestList 也會失敗。
- 輸入檢核不完整：必填欄位沒帶被當成預設值、日期格式錯誤回 500。
- 錯誤訊息格式不一致。
- 程式與測試沒有依規格比對的機制，程式與規格不一致時不會被發現。
- 沒有測試。
- 依賴公司框架的授權，框架預設對所有請求放行。
