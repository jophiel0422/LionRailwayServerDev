# 低（L）項目與 HOTFIX B15／R1 複核（6cf3ff9 → bf36f18）

路徑相對於 `server_repo/LionTech.InAPI.CENTCTRLAPI/`，行號為 bf36f18。以下判斷只依程式碼，未讀 repo 內 docs/、.github/。

| 編號 | 原問題（一句） | 狀態 | 證據（bf36f18） |
|---|---|---|---|
| L-01 | 送台鐵的 sellingWindow 寫死 "Test"/"test"/"LinoTravel" | 未變 | `ConfirmTktOrderService.cs:96`、`CreateTktOrderService.cs:90`、`ConfirmRefundTicketService.cs:136`、`ConfirmChangeTicketService.cs:231`、`CalculateRefundTicketService.cs:110`、`CalculateChangeTicketService.cs:142`、`AvailableSeatService.cs:40,55`、`UpdateOverTimeTicketJob.cs:48` 仍寫死；`BookingJob.cs:55` 仍是 `"LinoTravel"`（用於 1108、1271、1396） |
| L-02 | 回應整段把 "true"/"false" 字串換成布林 | 未變 | `ApiClientHelper.cs:220` 仍是整段 `Replace("\"true\"", "true")…`；本區間只加了節流監控埋點 |
| L-03 | DB 記錄的交易時間比實際送出晚 10 秒 | 未變 | `ApiClientHelper.cs:75` 先序列化 requestJson，`:88` 才呼叫 `AdjustExtTxTime`（`:323-351`） |
| L-04 | （已移到 OPTIMIZATION_BACKLOG） | 已不適用 | 不在本清單範圍 |
| L-05 | Swagger、測試台、監控、SFTP 主控台等不用登入 | 變嚴重 | `Program.cs:189-198` Swagger 仍無環境判斷；新增 `Program.cs:232-235` `UseStaticFiles(RequestPath="/api")`，且位於 `UseAuthentication`（:241）之前，使 wwwroot 全部頁面（reportCompare、trhSFTPConsole、transactionErrorLog、fileView、exceptionLogView、video 等）可經 `/api/*.html` 免登入取得，原「前提：正式區只轉 /api/*，根路徑頁面連不到」的緩解失效；另新增免登入端點見新發現 N2、N3 |
| L-06 | DB 停用開關對可並行排程無效；交還執行權不比對持有者 | 未變 | `SchedulerRunner.cs:39`、`65` 未改；`ScheduledJobStateRepository.cs:30`、`49-51` 未改；`BookingJob.cs:101` 仍 `AllowConcurrent => true`；同類新增見 N4 |
| L-07 | 退換票只看去程，半成功後回程無法系統退換 | 未變 | `ConfirmRefundTicketService.cs`、`ConfirmChangeTicketService.cs`、`ConfirmRefundTicketRepository.cs` 本區間無變更 |
| L-08 | 對外訂票確認時去回程不分 | 未變 | `ConfirmTktOrderRepository.cs` 無變更；`ConfirmTktOrderService.cs:160` 只多帶 `seatNo` |
| L-09 | 專案內 `.vs/` 暫存檔進版控 | 未變 | `LionTech.InAPI.CENTCTRLAPI/.vs/` 仍有 10 個追蹤檔；`.gitignore:111` 仍只有 `/.vs` |
| L-10 | 確認購票後對不上座位時票號／QR Code 空白且不報錯；多處更新不檢查筆數 | 未變 | `BookingJob.cs:1334-1352` 仍 `TryGetValue` 失敗後以 `confirmedSeat?.tktNo`、`?.qrCode` 寫 null；`TRH002Service.cs`、`CancelRequestService.cs` 無變更 |
| L-11 | 月報／季報漏帶年份預設 2027；人工退票月份格式錯回伺服器錯誤 | 部分修 | (2) 已修：`ReportService.cs:1499-1508` 改 `TryParse` 並檢查 1-12，錯誤時拋 `ApiErrorCode.ValidationError`（6cf3ff9 是 `int.Parse`）。(1) 未修：`DTOs/Report/ReportRequest.cs:71`（月報 year=2027）、`:76`（month=1）、`:99`（季報 year=2027）仍在，`ReportService.cs:161-166,190-193` 的預設處理仍不會生效 |
| L-12 | SFTP 主控台／測試端點／檔案上傳回傳例外原文 | 未變 | `TrhSFTPConsoleController.cs:99,123,165,173`、`TRHSftpTestController.cs`、`UploadfileService.cs` 無實質變更；`TrhSFTPService.cs:133` 改了訊息但仍含 Host/UserName 並經 ApiException 回傳；同類新增見 N2、N5 |
| L-13 | 報表比對頁未跳脫即塞入 innerHTML（XSS） | 未變 | `wwwroot/reportCompare.html:244,250`（錯誤訊息）、`282-301`（表格）、`304-307` `fmt()` 仍原樣回傳；本區間僅改版面。且因 L-05 的 `/api` 靜態掛載，此頁現在可經 `/api/reportCompare.html` 取得 |
| L-14 | 時間來源混用（本機時間／UTC+8／DB GETDATE） | 未變 | `UtcNow.AddHours(8)` 仍 3 處；`DateTime.Now`（.cs）171→182 處、`UtcNow` 6→22 處、SQL `GETDATE()` 82 處；未出現共用台北時間方法（細節見 N6） |
| L-15 | 文字代碼與數字欄位隱含轉換，可能整批失敗 | 未變 | `ReportRepository.cs:1584` `s.codeValue = tk.refdReason`；`ConfirmChangeTicketRepository.cs:65` `s.codeValue=psgrType` |
| L-16 | 送審上傳圖片的 FileStream 未關閉 | 未變 | `ProductService.cs`、`ProductReviewSubmitJob.cs` 無變更；`TrhSFTPService.cs` 只改 :133 訊息 |
| L-17 | 查當天餘座往前區間可能為過去時間；時間格式未檢查 | 未變 | `AvailableSeatService.cs` 及兩個 Request DTO 無變更；`QueryRemainSeatsService.cs` 只改輸出格式 |
| L-18 | 列表只依建立時間排序；錯誤紀錄列表頁碼未檢查 | 未變 | `OrdersRepository.cs:269` 仍 `orderBy: "createAt DESC"`；`RequestRepository.cs:62` 仍 `"createdAt DESC"`；`WatchServiceStatusController.cs:161-166` 仍直接傳 pageIndex/pageSize；`TransactionErrorLogRepository.cs`、`RepositoryBase.cs` 無變更 |
| L-19 | 乘車日報表 CSV 檔名用交易日名稱；CSV 公式注入 | 未變 | `ExportDailyReportCsvService.cs:51`（乘車日用 `TRH_DAILY_TRANS`）、`:87`（交易日用 `TRH_SALES_PERF`）；檔案無變更 |
| L-20 | （已併入 H-17） | 已不適用 | 不在本清單範圍 |
| L-21 | Cookie 簽章金鑰明文存 DB；無呼叫次數限制 | 未變 | `Program.cs:135-141` 仍以 `DbXmlRepository` 未加密存放；`DbPrincipalValidator.cs:42` 仍 `return true`；全專案無 `AddRateLimiter`。本區間新增的 `ITrhApiThrottle`（Redis Token Bucket）只限制我方對台鐵的外送流量，不是對進站請求的限制，僅部分緩解「耗用台鐵額度」，無法擋大量呼叫本服務 |

計數：已修 0、部分修 1（L-11）、未變 17、變嚴重 1（L-05）、已不適用 2（L-04、L-20）。

## HOTFIX_20261126 複核

### B15 單號溢位

狀態：已修，程式修法完整落地。

- commit `bea7ded`（2026-11-26，「修復序號問題 修福報表缺失最後一天問題」）修改兩處：`Infrastructure/Repositories/Request/RequestRepository.cs:97`、`Infrastructure/Repositories/Request/OrderRepository.cs:35`，皆由 `VARCHAR(5)` 改為 `VARCHAR(10)`，其餘不變。
- 所有出現處：bf36f18 全專案（排除 docs/）搜尋 `NEXT VALUE FOR`，程式實際取號只有這兩處（另外兩處是 `WatchDogService.TransactionErrorLog.cs:40,64` 註解與訊息、`transactionErrorLog.html:107` 註解）；全專案已無 `VARCHAR(5)` 轉型。
- 資料修補：B15 本身不需要修補資料。驗證 SQL（文件第 4 節）屬手動執行，repo 內無對應腳本；正式區 sequence 目前值無法確認。

### R1 月／季彙總漏最後一天

狀態：已修，程式修法完整落地。

- 同一 commit `bea7ded`：`Application/Services/Report/ExportReport/ExportReportService.cs:197`（季）、`:252`（月）拿掉 `.AddDays(-1)`，改傳不含結束日的 `quarterEndExclusive`／`monthEndExclusive`。
- 所有出現處：`InsertReportMonthBordingDataAsync` 的另一個呼叫點 `ReportService.cs:807` 傳 `date.AddMonths(1)`，`InsertReportQuarterBordingDataAsync` 的另一個呼叫點 `ReportService.cs:892` 傳 `inEndDateQ.AddDays(1)`（inEndDateQ 為季末日，結果等於下季 1 號），都符合 Repository SQL 的 `< @endDate`（`ReportRepository.cs:927,1214`）。`ExportReportService.cs:210` 剩下的 `quarterEndExclusive.AddDays(-1)` 只是 Excel 顯示用的季末日，不影響彙總。
- 資料修補：repo 內沒有對應的修補腳本、一次性端點或 migration（無 .sql 檔；提及 `ReportMonthBording` 的只有既有的 Repository／Service／Entity）。文件的修補方式是「用修正後版本重跑月結匯出」，該功能在 bf36f18 已可用，但正式區是否已找出受影響月份並重跑、已送出的季報是否重送，無法確認。
- 附帶：本區間 `ReportRepository.cs` 另改了月／季彙總的 `totalRefundTktPrice` 算法（約 :913-917、:1201-1204），即使沒有 R1，舊的月／季彙總列也會和新算法不一致，重算範圍可能需要比 R1 更廣（需向使用者確認）。

## 新發現（6cf3ff9 之後新引入的同類問題）

- N1（L-05 同類，主因）：`Program.cs:232-235` 新增 `app.UseStaticFiles(new StaticFileOptions { RequestPath = "/api" })`，放在 `UseAuthentication`（:241）之前，wwwroot 所有 HTML 都可經 `/api/<檔名>.html` 免登入存取，包含 L-13 的 reportCompare.html。
- N2（L-05／L-12／L-21 同類）：`Controllers/WatchDog/WatchServiceStatusController.cs` 新增 4 支免登入端點 `/api/Watch/TrhThrottle/Index|Status|History|ApiCallStats`（:207-363）。History、ApiCallStats 允許匿名查詢最長 30 天範圍的 ApiCallLog 彙總，可被用來大量查 DB；`:245`、`:352` 例外時回傳 `error = ex.Message`；`:86`（RefreshDog）同樣回傳 ex.Message。
- N3（L-05 同類）：`Controllers/Test/MockIntegrationTestController.cs` 新增 10 支 `[AllowAnonymous]` POST 測試端點（:55-621），未限開發環境；雖用假物件不碰真 DB／台鐵／Redis，但正式區任何人都能呼叫，其中 `throttle/redis-auto-recovery`（:583）每次會佔住請求約 11 秒。
- N4（L-06 同類）：`Application/HostedServices/TrhThrottleMonitorHostedService.cs:17,116` 直接呼叫 `TrhThrottleAlertJob.RunAsync`，不經 `SchedulerRunner`，DB 的排程停用開關對它無效，也不寫 JobRunLog（只靠自己的 leader lock :174）。
- N5（L-12 同類，需登入）：`Controllers/Test/TeamsNotificationTestController.cs:83`、`Controllers/Logging/ExceptionLogViewerController.cs:73,95,112` 把 ex.Message 直接回給呼叫者。
- N6（L-14 同類）：新增的節流監控以 UTC 存 `TrhThrottleMetricsHistory.recordedAt`，而 ApiCallLog 用 `DateTime.Now`，`WatchServiceStatusController.cs:289-293,389-390` 靠 `TimeZoneInfo.Local` 轉換對齊，又多一種時間來源；`DateTime.Now` 使用處 171→182。
- N7（L-12 同類，輕微）：`Application/Services/TrhSFTP/TrhSFTPService.cs:133` 改寫後的 SFTP 設定不完整訊息仍帶出 Host 與 UserName（並少了結尾大括號），經 ApiException 回傳給呼叫者。
