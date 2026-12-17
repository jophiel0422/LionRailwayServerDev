# 6cf3ff9..bf36f18 新增程式審查（新問題）

範圍：`git -C server_repo diff 6cf3ff9..bf36f18`，不含 wwwroot/lib、repo 內 docs/ 與 .github/。路徑相對於 `server_repo/LionTech.InAPI.CENTCTRLAPI/`，行號以 bf36f18 為準。只讀程式碼，沒有 build 或執行。機密只寫位置。

## 一、免登入判斷的實際機制（先釐清）

`Common/Auth/TrhAllowAnonymousConvention.cs:52-57`：控制器名稱 `StartsWith("TRH")`，或 `Equals("Test")`（是完全相等，不是「Test 開頭」），或列在 `appsettings.json:98` `Auth:AnonymousControllers`（`Schedule`、`Tickets.GetETicket`、`InApi`），才會整個控制器免登入。其餘都靠 `Program.cs:173-176` 的全域 `AuthorizeFilter(RequireAuthenticatedUser)` 擋住，除非 action 自己標了 `[AllowAnonymous]`。

| 新增端點 | 免登入？ | 依據 |
|---|---|---|
| `POST /api/test/mock/booking/*`（5 支）、`/api/test/mock/throttle/*`（5 支） | 免登入 | `Controllers/Test/MockIntegrationTestController.cs:56,79,104,136,168,473,506,538,584,621` 每支都有 `[AllowAnonymous]`。已確認全部使用檔內假 Repository／假 TRH API／記憶體限流（`new BookingJob(Fake...)` 243、321、405 行；`FakeTransactionExecutor` 1033 行），不碰真實 DB、台鐵、Redis |
| `GET /api/test/teams/samples`、`POST /api/test/teams/send-sample` | 需登入 | `TeamsNotificationTestController`，名稱不等於 `Test`、沒有 `[AllowAnonymous]` |
| `/api/ExceptionLogViewer/Index`、`QueryCategories`、`QueryDates`、`QueryEntries`、`Download` | 需登入 | `ExceptionLogViewerController` 沒有 `[AllowAnonymous]`、不在設定清單 |
| `GET /api/Watch/TrhThrottle/Index`、`/Status`、`/History`、`/ApiCallStats` | 免登入 | `Controllers/WatchDog/WatchServiceStatusController.cs:208,234,257,363` 有 `[AllowAnonymous]` |
| `/api/*` 靜態檔（wwwroot 全部檔案） | 免登入 | `Program.cs:232-235` 新增 `UseStaticFiles(RequestPath="/api")`，位於驗證 middleware 之前 |

路徑穿越：`ExceptionLogViewerService.cs:180-195` 的 category／date 檢核有效（擋 `..`、`/`、`\`，date 限 yyyyMMdd），未發現可讀任意檔。另 `WatchDogService.cs:896-905` 的 `ReadLogFileName` 已改用 `Path.GetFileName` + `GetFullPath` 前綴檢查，`/api/Watch/ReadLogFileName`、`DownloadLogFileName` 這兩支的路徑穿越（C-03 的一部分）已修正，但仍免登入可讀 WatchDog 目錄下檔案；C-03 其他端點未在本次範圍重驗。

DI 生命週期：新註冊（`Infrastructure/DependencyInjection.cs:77-110`、`Program.cs:90`）都是 singleton 依賴 singleton 或 `IServiceScopeFactory`；`TrhThrottleMonitorHostedService` 透過自建 scope 取 scoped 的 Job／Repository，沒有發現 singleton 吃 scoped 的錯誤。

## 二、問題清單

| 暫編號 | 嚴重度 | 問題 | 檔案:行號 | 觸發條件與後果 | 建議修法 |
|---|---|---|---|---|---|
| N-01 | 高 | 限流等待被算進「單次嘗試 5 秒逾時」內，排隊越久，電文越可能在送出後被逾時取消再重送，讓 C-10（逾時重送造成台鐵已處理、我方記失敗或重複）更容易發生 | `Infrastructure/DependencyInjection.cs:276`（單次逾時）、`:281-282`（TrhThrottleHandler 位於逾時之內）、`Infrastructure/HttpClients/Handlers/TrhThrottleHandler.cs:23`、`Infrastructure/Throttling/ITrhApiThrottle.cs:132-138` | 舊版 BookingJob 是在呼叫 API 之前取許可（逾時之外）；新版改在 HttpClient pipeline 內取，等待本機 semaphore、跨 Pod 併發號誌（20~50ms 輪詢）、速率視窗（最多約 1 秒一輪）、以及 Redis 本身的回應時間，全部吃同一個 5 秒預算。尖峰（例如 00:00 大量預約單同時到期）排隊 4 秒多時，請求送到台鐵後只剩幾百毫秒就被取消，Polly 視為 transient 重試：TRH002 會重送確認（最多 200 次）、TRH005／TRH007 重送退換票、TRH001 留下孤兒劃位。Redis 變慢（StackExchange 預設逾時 5 秒）時，所有台鐵電文都會在送出前就逾時、耗盡重試 | 把取得許可移到單次逾時之外（handler 放在 resilience handler 外層、或在 pipeline 最外層另外包），或單次逾時只從實際送出開始計時 |
| N-02 | 中 | 固定視窗以各 Pod 本機時鐘切秒，且與台鐵的秒邊界不對齊，任一台鐵秒內實際可送到約 2×18=36 次，18 的安全餘裕擋不住 | `Infrastructure/Throttling/RedisTrhRateLimiterStore.cs:73-78`（`DateTimeOffset.UtcNow` 決定 key）、`:26-53`；`appsettings.json` `TrhApiThrottle:PermitsPerSecond` | (1) 我方第 N 秒尾送 18 次、第 N+1 秒頭再送 18 次，只要台鐵的秒邊界不剛好對齊，這 36 次落在台鐵同一秒；(2) 兩個 Pod 時鐘差異時，同一實際秒會寫進不同的視窗 key，各拿 18。後果是持續觸發 S00450，靠重試吸收，TRH002 確認延後、電文量放大 | 視窗時間改在 Lua 內用 Redis `TIME` 取得；限流演算法改滑動視窗或每 50ms 一格的 token 速率（例如每 1/18 秒一個），不要用整秒固定視窗 |
| N-03 | 中 | Redis 降級的額度假設「剛好 2 個 Pod、且同時降級」，部分 Pod 降級或 Pod 數增加時會超過台鐵每秒 20 次 | `Infrastructure/Throttling/ITrhApiThrottle.cs:122-124,237,244-253`；`appsettings.json:39` `FallbackPermitsPerSecond` | 降級是各 Pod 自己判斷（某 Pod 對 Redis 逾時一次就降級 10 秒），此時其他 Pod 仍用 Redis 的 18 次，加上降級 Pod 的本機 9 次＝27 次/秒，且降級 Pod 的流量不會計入 Redis；HPA 或部署時 Pod 變 3 個以上，全面降級也會超過 18。跨 Pod 併發號誌同時失效，只剩每 Pod 20 的本機上限 | 降級額度依實際 Pod 數計算（例如由設定的 Pod 上限除），或降級期間改為保守的固定低額度並告警；部署上固定 replica 數 |
| N-04 | 中 | Redis 整個故障時監控與告警全部失效：降級旗標寫在 Redis、告警只在取得 Redis 鎖後才跑 | `Application/HostedServices/TrhThrottleMonitorHostedService.cs:61-64,174-190`；`Infrastructure/Throttling/ITrhThrottleMetrics.cs:224-232` | Redis 連不上時 `TryAcquireLeaderLockAsync` 回 false，該輪不執行 `TrhThrottleAlertJob`，也不寫歷史快照；`MarkDegradedAsync` 寫 Redis 也必然失敗。「Degraded」告警只有在 Redis 對監控正常、對限流失敗時才會發，最需要告警的情境（Redis 掛掉、各 Pod 改用本機限流，見 N-03）完全不會通知 | 取鎖失敗屬於 Redis 例外時，本機直接發一則「Redis 無法連線」告警（本機節流）；降級狀態同時保留在本機記憶體 |
| N-05 | 中 | 免登入的節流監控 API 允許查 30 天範圍，直接對 ApiCallLog 做彙總，任何人都能反覆打重查詢；`/Status` 每次也對 Redis 做 SCAN 與 ZREMRANGEBYSCORE | `Controllers/WatchDog/WatchServiceStatusController.cs:257-300,363-385`；`Infrastructure/Repositories/Logging/ApiCallLogRepository.cs`（新增 `GetTrhCallCountsByMinuteAsync`、`GetTrhCallStatsByTransCodeAsync`）；`Infrastructure/Throttling/ITrhThrottleMetrics.cs:308-361` | 參數 `fromUtcMs`／`toUtcMs` 可任意給，上限 30 天；SQL 依賴的索引（註解說是 `requestAt INCLUDE transCode`）不含 `apiSuccess`，30 天範圍要逐筆回表，commandTimeout 30 秒。匿名者並行呼叫即可拖慢與訂票共用的正式 DB；狂打 `/Status` 會增加限流路徑上 Redis 的負載，Redis 變慢再經 N-01 放大成台鐵電文逾時 | 這四支改為需登入；範圍上限縮到數小時並加快取；`/Status` 不做寫入（ZREMRANGEBYSCORE）也不做 SCAN（降級旗標改用單一 hash） |
| N-06 | 中 | 交易日明細改 JOIN Ticket 時只用 extOrderNo＋traOrderNo，同一批劃位的多張票共用這兩個值，明細列會重複成最多 9 倍 | `Infrastructure/Repositories/Report/ReportRepository.cs:843-848` | BookingJob 一個 TRH001 批次（最多 9 張）共用同一個 extOrderNo（`BookingJob.cs` `sharedExtOrderNo`）與同一個 traOrderNo；換票後新舊票列也可能同值。`QueryDailySettlementDetail`（`ReportService.cs:119-125`）回傳的列數與每列票價都被重複，`rowCount` 錯，前端或匯出若加總金額就多算 | JOIN 改用唯一鍵（`tktNo`，或 `seatUUID`／`passengerSeq` 等能對到單張票的欄位），或改成 OUTER APPLY TOP 1 只取 bookOrdrNo |
| N-07 | 中 | S00451 改判「待重試」沒有次數或時間上限，且條件是「任一候選車次出現過 S00451」而非「只有 S00451」 | `Application/Services/Schedule/Jobs/BookingJob.cs:275-282,350-361,1138` | 只要某方向沒劃到任何座位、且任一批次回 S00451，整張需求單就標 6、該方向 finishAt 留空，下一輪（`RequestRepository.cs:221` 會撿 status 6）再全部候選車次重打 TRH001。若 S00451 是持續狀態（訊息為「尚未開放此來源使用服務」，可能是權限或設定問題而非未開賣），會一直重打到乘車日過後才因其他錯誤結束，期間佔用全公司共用的每秒額度，需求單顯示「待重試」也沒有告警 | 加重試上限或截止時間（例如超過預計開賣時間 N 分鐘仍 S00451 就判失敗並通知）；條件改為該方向所有失敗都是 S00451 |
| N-08 | 中 | Redis 密碼以明文寫在 repo 的設定檔（H-05 同類的新增項目） | `appsettings.json:59` `Redis:ConnectionString` 的 password 段 | 能讀 repo 且能連到叢集內 Redis 的人，可改寫 `trh:cc:*` 併發號誌（塞滿即可讓所有台鐵電文排隊到逾時、訂票全停）或刪改限流與監控 key | 移到 K8s Secret／環境變數，並更換此密碼；建議併入 H-05 處理 |
| N-09 | 低 | 任何登入員工都能不限次數對 Teams 頻道送出「🔴 台鐵電文重試全部耗盡」等告警樣板卡片，且不經節流 | `Controllers/Test/TeamsNotificationTestController.cs:55-85` | 正式區也會註冊這支；送到的是正式設定的 Webhook，造成假告警與洗版，真告警容易被忽略 | 正式區不註冊測試控制器，或限制管理角色並套用節流 |
| N-10 | 低 | 告警節流與 leader 鎖不一致：節流紀錄是每個 Pod 各自的 static 字典，鎖在 Pod 間輪流取得，同一告警可能每 15 分鐘每個 Pod 各發一次 | `Application/Services/Schedule/Jobs/TrhThrottleAlertJob.cs:21,136-153`；`TrhThrottleMonitorHostedService.cs:25,184` | 2 個 Pod 時重複告警約 2 倍；另 `TrhThrottleAlert` 也是 `IScheduledJob`，可被既有免登入的排程觸發入口（C-05）手動觸發 | 節流時間記在 Redis（`SET NX EX`），與 leader 鎖同源 |
| N-11 | 低 | `/api` 前綴靜態檔讓 wwwroot 所有頁面在正式網域免登入可取，包括原本只透過需登入控制器提供的頁（例如 `exceptionLogView.html`） | `Program.cs:232-235` | 頁面本身只是 HTML，資料 API 仍各自驗證，直接後果小；但之後放進 wwwroot 的任何檔案都會自動對外公開，且繞過各控制器對頁面的權限設計 | 只把需要的 `css/`、`lib/` 子目錄掛到 `/api`（用 `FileProvider` 指到子目錄），不要整個 wwwroot |
| N-12 | 低（需確認） | 乘車日系列報表的「退票票價」改成「手續費＋原票價（狀態 6）＋finalPrice（狀態 8）」，交易日系列仍用 `refundTktPrice`，兩組報表對同一批退換票的定義不同 | `Infrastructure/Repositories/Report/ReportRepository.cs:618-623`（日乘車）、`:911-918`（月乘車）、`:1200-1205`（季乘車）；對照 `:738-739`（日交易，未改） | 是否符合台鐵報表定義需對規格確認；若交易日報也應同定義，`availableBalance`（`:763-768` 以 totalRefundTktPrice 計算）會與乘車日報表對不起來；狀態 6 加原票價延續 H-19「換票原票票價算兩次」的疑慮 | 對照台鐵報表規格統一兩組公式，並在同一處定義 |

## 三、BookingJob 與既有 C-08～C-10 的關係

- S00451 重試只發生在「該方向沒有劃到任何座位」的分支（`BookingJob.cs:266-283`），不會進入 TRH002，沒有新增重複購票路徑；C-08、C-09 沒有變差。
- 訂票順序調整（愛心／愛陪單元排到最後，`BookingJob.cs:436-519`）只改佇列順序，配對計算不變，未發現重複劃位。
- 限流從 BookingJob 包住整個呼叫（含 TRH002 最多 30 分鐘重試都佔著許可）改到 pipeline 內每次嘗試取許可，這點是改善；但如 N-01 所述，等待時間改吃單次逾時，C-10 的觸發機率變高。
- `ApiClientHelper` 呼叫 `client.SendAsync` 沒有傳 CancellationToken（`Infrastructure/HttpClients/Core/ApiClientHelper.cs:124`），BookingJob 的輪次預算取消不會中止排隊中的電文，與既有 C-09（超過需求單鎖 5 分鐘仍在送）同一方向，本次沒有修正。

## 四、其他確認過、未列為問題的項目

- Lua 腳本（`RedisTrhRateLimiterStore.cs:26-53`、`ITrhConcurrencyLimiterStore.cs:40-49`）各自單次 EVAL，內部原子；問題在時鐘來源（N-02），不在原子性。
- 取消／逾時時 concurrency slot 有釋放：`TrhThrottleHandler` 用 `await using`，`AcquireAsync` 失敗路徑也有釋放（`ITrhApiThrottle.cs:140-148`）；Pod 異常終止時靠 60 秒租約 TTL 回收。
- 監控歷史表每分鐘 1 列、保留 30 天（約 4.3 萬列），寫入量可接受。
- 監控／告警流程的例外都有記 log，沒有被靜默吞掉（fire-and-forget 的計數器失敗只記 Warning，可接受）。
- `OrdersRepository.cs` 改用 `STUFF + FOR XML PATH`、`QueryBookingTimeAndBookedCountRepository.cs` 改為三欄去重，都是參數化查詢，沒有注入；去重修正是改善。
- `ExceptionLogViewer` 頁面輸出有做 HTML 跳脫（`wwwroot/exceptionLogView.html:237-248`）。
- `appsettings.json` 本次新增的設定中，明文機密只有 N-08 一處；`TrhSFTPService.cs` 拿掉了錯誤訊息中的密碼欄位提示。
