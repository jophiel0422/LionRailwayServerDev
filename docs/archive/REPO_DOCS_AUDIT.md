# repo 規範文件盤點（2026-11-26）

對象：`server_repo` 內的開發規範文件，逐份對照實際程式碼驗證（唯讀，未修改 repo）。
路徑：文件以 `docs/` 開頭者指 `LionTech.InAPI.CENTCTRLAPI/docs/`；程式路徑省略 `LionTech.InAPI.CENTCTRLAPI/`。

判定：**可用**＝內容與程式相符／**需修正**＝大致正確但有具體錯誤／**不可用**＝過時或會誤導。

---

## 一、總表

| 文件 | 用途 | 判定 | 最主要的問題 |
|------|------|------|--------------|
| `.github/copilot-instructions.md` | Copilot 總規則 | 需修正 | 要求繼承不存在的 `BaseRequest`；交易範例缺必填 `scopeName` → 照做無法編譯 |
| `.github/copilot-memory/README.md` | Copilot 記憶機制 | **可用** | — |
| `.github/copilot-memory/long_term/conventions.md` | 團隊踩雷紀錄 | **可用** | 行號偏移、引用只在本機的 archive 檔 |
| `.github/prompts/*.prompt.md`（4 份） | VS Code 指令 | 需修正 | 引用的 SOP／指南全是舊中文檔名（全部失效）；new/fix-spec 要求 `BaseRequest`；型別對照缺 DECIMAL；`new-job` 沒有 prompt 檔 |
| `docs/README.md` | 文件入口 | 需修正 | 索引分類錯、漏列 5 份、連到已刪的 `docs/diff`、netpages 說明矛盾 |
| `docs/ai/SOP-AddFrontendAPI.md` | 新增前端 API 樣板 | 需修正 | 指定的參考實例（Tickets）本身不符 SOP；手動註冊規則不完整 |
| `docs/ai/SOP-AddTable.md` | 新增資料表樣板 | **可用** | 型別對照補 DECIMAL 即可 |
| `docs/ai/SOP-AddEDI.md` | 新增排程 Job 樣板 | 需修正 | 逾時回收 SQL 樣板是**已修過的錯誤寫法**；方法名／回傳型別與實作不符；章節引用失效 |
| `docs/ai/SolutionLog.md` | 重構踩雷紀錄 | 需修正 | 命名空間表錯；宣稱已收斂的日期處理在程式中已回歸 |
| `docs/guides/API_guide.md` | 回應格式、錯誤處理、Controller 拆分 | 需修正 | `BusinessSubCode` 範例無法編譯（rCode 實為 `B3003` 不是 `B3`）；`0000`/`4000`/`5000` 少了 `S` 字首 |
| `docs/guides/ConstracturGuide.md` | 資料夾與命名規範 | 需修正 | 宣稱 Controllers「現況正確」不實；Product 檔案地圖是虛構的；實際的 `{Feature}/{Action}/` 慣例沒寫 |
| `docs/guides/RepositoryAndTransacation.md` | Repository 與交易 | 需修正 | **所有交易範例缺 `scopeName`**；`ignoreNullValues` 說法與多數 Repository 不符；未說明 TransactionErrorLog |
| `docs/guides/CommonTool.md` | 共用工具清單 | **錯誤處理章節不可用**，資料存取章節可用 | §1.2 錯誤碼表是重構前舊版（含不存在的 `ExternalServiceError`）；§4.2 `TrhResponseHelper` 回傳型別寫錯 |
| `docs/guides/UserSSo.md` | SSO＋Cookie 驗證 | 需修正 | 登入路由應為 `api/Common/SerpSingleSignOn`；Cookie 預設值應為 480/120/30；免驗證規則不完整 |
| `docs/guides/UnitTestGuide.md` | 單元測試 | 需修正 | 寫 net8.0（實為 net10.0）；**Tests 專案不在 .sln 內**，「建置方案會一併編譯測試」不成立 |
| `docs/guides/BackendEdiDesign.md` | 排程框架設計 | 需修正 | 介面簽章、單據狀態碼（實際 `0/2/6→1`，文件 `0/4→3`）、Job 清單都已變；未記載事件觸發的背景服務 |
| `docs/guides/MsgToTeams.md` | Teams 通知 | **不可用**（第八章可保留） | 主體的 Graph API 方案從未實作；實際的 Webhook 通知器幾乎沒文件；檔尾殘留 AI 對話文字 |
| `docs/guides/MsgToLineBot.md` | LINE 串接教學 | **不可用** | 本專案沒有任何 LINE 程式碼；範例是 .NET Framework、別專案命名空間；格式損壞；含 `VerifySignature` 直接 `return true` 的不安全範例 |

**結論：17 份中，只有 3 份可以直接採信**（copilot-memory README、conventions.md、SOP-AddTable）。其餘使用前要對照本報告；`MsgToLineBot`、`MsgToTeams` 第一～七章、`CommonTool` 錯誤處理章節不要參考。

---

## 二、會讓人（或 AI）寫出無法編譯／錯誤程式的問題（優先修正）

| # | 問題 | 出處 | 實際 |
|---|------|------|------|
| 1 | Request DTO 要繼承 `BaseRequest` | `copilot-instructions.md:155,222`、`fix-spec.prompt.md:48`、`new-api.prompt.md:28` | **類別不存在**；SOP 與 guides 寫「不繼承」 |
| 2 | `ITransactionExecutor.ExecuteAsync(DbSource, async (conn, tx) => …)` | `copilot-instructions.md:255`、`RepositoryAndTransacation.md:78,102,150,236`、`CommonTool.md:190-194` | 必填 `string scopeName`（`Application/Interfaces/Persistence/ITransactionExecutor.cs:46-63`） |
| 3 | `BusinessSubCode.OrderStatus` 當常數、rCode `B3` | `API_guide.md:112,182-195,282` | 巢狀 class，例 `OrderStatus.RequestAlreadyCancelled = "3003"` → `B3003`（`Common/ApiErrorCode.cs:80-140`） |
| 4 | 錯誤碼表含 `ExternalServiceError`、無 S/B/T 字首 | `CommonTool.md:57-67` | `Common/ApiErrorCode.cs:62-71` |
| 5 | `TrhResponseHelper` 回傳 tuple | `CommonTool.md:271-282` | `void EnsureSuccess<T>`，失敗直接 throw（`Application/Services/TrhResponseHelper.cs:42-84`） |
| 6 | `IScheduledJob`／`IJobAuthPolicy` 簽章 | `BackendEdiDesign.md:129-134,152-158` | 多了 `ReclaimTimedOutAsync`、`RunAsync` 回傳 `Task<int>`；`IJobAuthPolicy` 是 `void Ensure(...)` 失敗 throw |
| 7 | 逾時回收 SQL 樣板 `WHERE status=<處理中>` | `SOP-AddEDI.md:171-173` | 實作已改為依 `lockedAt` 判斷並只把 status=1 放回（`Infrastructure/Repositories/Request/RequestRepository.cs:191-197`），註解說明是為修正終態單殘留鎖的 bug |
| 8 | 4 個 prompt 檔引用的文件 | `SOP-新增*.md`、`API開發規範指南.md` 等 | 已改名為 `SOP-Add*.md`、`API_guide.md`、`ConstracturGuide.md`、`SolutionLog.md` |

## 三、文件之間的矛盾

- **錯誤碼**：API_guide（S/B/T 新制）vs CommonTool §1.2（舊制）
- **TrhResponseHelper**：API_guide（void＋throw）vs CommonTool §4.2（tuple）
- **繼承 BaseRequest**：copilot-instructions、prompts（要）vs SOP-AddFrontendAPI、guides（不要）
- **Service 粒度**：API_guide「一個 Action 一個 Service」vs ConstracturGuide 範例 `IProductService`（Feature 級）
- **範本功能**：API_guide 指定 Request，ConstracturGuide 用 Product 當完整地圖，而 Product 是最不符合規範的功能
- **介面路徑**：兩份 guide 都寫平放 `Interfaces/Services/{Feature}/I*Service.cs`，實際主流是 `{Feature}/{Action}/` 兩層
- **日期解析**：`copilot-instructions.md:205` 說 `ToNullableDateTime` 未涵蓋 `yyyyMMddHHmmss`，SolutionLog 與程式都已支援
- **`docs/diff/` 已刪除**，仍被 copilot-instructions、README、SOP-AddFrontendAPI、SolutionLog 引用
- **DI 自動註冊規則沒有任何一份完整說明**：Scrutor 依名稱註冊（`*Service`、`*Runner`、`IScheduledJob` 實作、`Infrastructure.Repositories` 命名空間下的 `*Repository`），其餘須手動註冊（`Application/DependencyInjection.cs:14-42`、`Infrastructure/DependencyInjection.cs:54-75`）

## 四、程式碼不符合文件規範（現況，非文件錯）

這些是「規範合理、程式沒照做」，新寫的程式應照規範，舊的是否整理需團隊決定：

- **namespace 與資料夾不一致約 30 處**：例 `Controllers/TRH101~105` 的 namespace 是 `Controllers.TestController`；`Infrastructure/Repositories/Tickets/ConfirmChangeTicket/ConfirmChangeTicketRepository.cs` 掛在 `...CalculateChangeTicket`；`Application/Services/Product/ProductService.cs` 是 `...Services.ProductService`
- **Controller 未用 partial／Actions 拆分**：Product（12 個 Action 一個檔、絕對路由）、ReportCompare、Video、WatchDog、FileView
- **Action 檔命名不合規**：`Controllers/Tickets/Actions/QueryRemainSeatsController.cs`（應為 `TicketsController.QueryRemainSeats.cs`）、`CommonController.GetCodeListController.cs`
- **Controller 內 try-catch／自組回應**：FileView、TrhSFTPConsole、WatchServiceStatus、TRHSftpTest
- **Application 層依賴 Infrastructure**：66 個檔案（例：`IRequestRepository` 用 `Infrastructure.Persistence.PagedResult`）；SOP-AddTable 的樣板本身也這樣寫
- **0 byte 空檔被追蹤**：`Application/Interfaces/Repositories/ApiCallLog/IApiCallLogRepository.cs`、`Infrastructure/Repositories/ApiCallLog/ApiCallLogRepository.cs`（正式版在 `Logging/`）
- **日期解析鐵則已回歸**：`TRH101Service.cs:196-199`、`ProductService.cs:561-564`、`TRH002Service.cs:121-122,153` 仍寫死格式；Application 層共 68 處直接 `DateTime.Parse*`（ReportService 一檔 37 處）
- **排程記錄失真**（`SchedulerRunner`）：`lastResult` 永遠被清成 NULL；限時收工時處理筆數記成 0；被停用的 Job 顯示成「另一個實例執行中」
- **測試**：Tests 專案不在 `.sln`；`TestEDI_VisibleJob` 未 await 寫入（fire-and-forget），且是會上正式環境的測試 Job
- 其他：`IReportChechRepository` 拼字錯誤；介面與實作的子資料夾名不一致（`CodeList` vs `GetCodeList`）

## 五、安全性（已列入 TEAM_REPORT A6、A7）

- **排程觸發端點沒有驗證**：`ScheduleController` 是 `[AllowAnonymous]`，又列在 `Auth:AnonymousControllers`；`JobAuthPolicy` 只檢查 `source=Manual`，其他值（含亂填）一律放行；另有未記載的 **GET** `api/Schedule/ExecuteJob?jobType=&source=`。→ 任何能連到服務的人都能觸發 Booking 等排程。文件（BackendEdiDesign §3.1）要求 Edi 來源需驗證，程式未實作；DisableAuth 的正式環境防護也未實作。
- **`MsgToLineBot.md` 的不安全範例**：簽章驗證直接 `return true`、用 `==` 比對簽章。

## 六、reference（資料規格）簡查

| 文件 | 結果 |
|------|------|
| `docs/reference/TRH_DB_Schema.md` | 與測試站實際結構比對：少了 `FilesLog`、`opagm20`、`train_fare` 三張表；7 張報表表欄位不一致（例：文件 `totalRefundExchangeCnt`、實際 `totalRefundCnt`）。程式碼大致跟實際 DB 走，文件落後 |
| `docs/reference/TRH_TELEGRAM_SPEC.md` | 台鐵 8/27 版，已過時（見 TEAM_REPORT B4）；改用 `railway_server/docs/trh_spec/` |
| `docs/reference/TRH_API_SPEC.md`、`TRH_EXTERNAL_API_SPEC.md` | 未比對（4,977 行，需要時再對照 Controller 路由與 DTO） |
