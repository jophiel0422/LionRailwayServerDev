# C-xx／H-xx 問題於 bf36f18 的狀態核對

依據：docs/CODE_REVIEW_ISSUES_20261127.md 第 61～486 行（基準 6cf3ff9），對照 server_repo HEAD bf36f18。路徑皆相對於 `server_repo/LionTech.InAPI.CENTCTRLAPI/`。只以程式碼為準；未印出任何機密值。

計數：已修 1｜部分修 2｜未變 29｜變嚴重 1｜已不適用 0（共 33 項）

| 編號 | 原問題（一句） | 狀態 | 證據（bf36f18 檔案:行號與說明） |
|---|---|---|---|
| C-01 | TRH001～105 直通端點不用登入即轉送台鐵 | 未變 | `Common/Auth/TrhAllowAnonymousConvention.cs:52-65` 規則未改（檔案無變更）；`Program.cs:166-176` 照常套用。另見新發現 N1：wwwroot 改掛到 `/api` 後測試頁 `trh-test.html` 也可經 /api 路徑取得 |
| C-02 | CreateTktOrder／ConfirmTktOrder 免登入，可用作業金買票 | 未變 | `appsettings.json:98` 免登入清單仍含 `InApi`；`ConfirmTktOrderService.cs` 只在 :160 多帶 seatNo，檢查邏輯未變 |
| C-03 | ReadLogFileName／DownloadLogFileName 免登入且可路徑穿越 | 部分修 | `WatchDogService.cs:896-905` 改為 `Path.GetFileName` 並檢查完整路徑須在 WatchDog 目錄內，`../` 與絕對路徑已擋；但 `WatchServiceStatusController.cs:94-128` 三支（含清單、讀檔、下載）仍 `[AllowAnonymous]`，任何人仍可讀 WatchDog 目錄下所有檔案 |
| C-04 | TrhSFTPConsole 免登入可操作台鐵 SFTP（含刪正式區目錄） | 未變 | `Controllers/TrhSFTP/*`、`TrhSFTPConsoleService.cs`、DTO 皆無變更；控制器名稱 TrhSFTPConsole 仍命中 TRH 開頭免登入規則。`wwwroot/trhSFTPConsole.html` 只改版面 |
| C-05 | ExecuteJob 免登入、自稱 source=Edi 即可觸發排程，且接受 GET | 未變 | ScheduleController／JobAuthPolicy／ExecuteJobService 無變更；`appsettings.json:98` 仍列 `Schedule`；`BookingJob.cs:101` 仍 `AllowConcurrent => true`。新增可被觸發的 jobType `TrhThrottleAlert`（`TrhThrottleAlertJob.cs:43`，見 N6） |
| C-06 | 交易錯誤紀錄列表／重放／結案／備援匯回免登入，重放不檢查狀態 | 未變 | `WatchServiceStatusController.cs:161-199` 四支仍 `[AllowAnonymous]`，結案人仍取 `request.ResolvedBy`（:187）；`WatchDogService.TransactionErrorLog.cs` 無變更 |
| C-07 | GetETicket 列在免登入清單，猜單號可下載別人電子車票 | 未變 | `appsettings.json:98` 仍含 `Tickets.GetETicket`；GetETicketController／Service 無變更；需求單號仍為 REQ-日期-流水號（`RequestRepository.cs:97` 只改 CAST 長度） |
| C-08 | TRH002 成功後寫 DB 被本輪時限取消，被記為失敗且無補寫紀錄 | 未變 | `BookingJob.cs:1287` TRH002 呼叫仍不受 ct（`CallTrh002Async` :1457-1460 不傳 ct）；`:1310` 寫 DB 仍傳 ct；`:141-150` 例外仍標 status 4；`DependencyInjection.cs:118-121` TRH002 總時限仍 1800 秒。限流改到 HttpClient pipeline（`TrhThrottleHandler.cs:23`）不影響此路徑 |
| C-09 | 需求單鎖 5 分鐘、TRH002 可跑 30 分鐘，兩份排程重複購票 | 未變 | `BookingJob.cs:32` TimeoutMin=5、`:101` AllowConcurrent、`:240-247` 已有票只認已確認座位；RequestRepository 回收鎖／寫回邏輯無變更 |
| C-10 | 逾時重送後台鐵回 S10120 被當成失敗 | 未變 | 全專案程式碼仍無 `S10120` 處理；`BookingJob.cs:1297` 非 S99509 一律 Failed。重送條件反而新增 S00450（`DependencyInjection.cs:237-248`，同一請求再送，見 N8） |
| H-01 | 每小時頭 10 分鐘呼叫 RefreshDog 會被登入成寫死的員工 | 未變 | `WatchDogService.cs:608-612` 仍在 xx:00～09 以寫死帳號呼叫 `GetSerpSingleSignOn`；`WatchServiceStatusController.cs:74-76` 仍免登入；`wwwroot/watchDog.html:243-247,366` 仍每 10 分鐘自動呼叫。本次只補了 SSO 檢查失敗的描述文字（:591-600） |
| H-02 | `/api/test/sftp/upload` 免登入可上傳任意檔到台鐵 SFTP | 未變 | `Controllers/Test/TRHSftpTestController.cs` 與匿名規則皆無變更 |
| H-03 | 五支報表排程 API 免登入；日期錯誤退回 0001 年；月報不檢查月份已結束 | 部分修 | `ReportService.cs:461,469` 日期格式錯誤改退回「今天-6／今天-1」，0001 年逐日掃 SFTP 情境已消失；`ExportTrhReport`（:778-951）格式錯誤改退回上個月。仍未修：免登入（ReportController 無變更）、區間無上限、`:486` 照刪、月報仍不檢查月份已結束、`CheckReportEDI` :1009-1010 區間無上限 |
| H-04 | 內部週報產生與 GetFile 下載免登入 | 未變 | ReportController、`CommonController.GetFileController.cs` 無變更；`ReportService.cs:1526-1643` 週報產檔與 Teams 通知邏輯未變 |
| H-05 | repo 內含台鐵 SFTP 帳密、Teams webhook、SSO 員編／sessionId、報表白名單 | 變嚴重 | 原有機密仍在：`appsettings.json:71-87`（白名單）、`:112,115`（SFTP 帳密，:115 註解仍寫正式區密碼）、`:123,129`（webhook）、`WatchDogService.cs:612`、`watchDog.html:90,198`、`trh-test.html:434-435,576`；`TrhSFTPConsoleService.cs:26-33` 未變。新增 `appsettings.json:59` Redis 連線字串內含密碼 |
| H-06 | 取消預約單與排程競態／去程已訂仍可取消 | 未變 | CancelRequestService、TransactionExecutor 無變更；RequestRepository 只改單號 CAST |
| H-07 | 一批寫 DB 出錯，同方向已扣款的票都不算進已訂張數 | 未變 | `BookingJob.cs:290-299` 只在 Stage2 正常回傳時累加 gotCnt；`:328-340` 例外仍直接結案該方向；本次變更只動排隊順序與 S00451 |
| H-08 | 內部 ConfirmTktOrder 扣款後寫入失敗無紀錄、可搶排程座位、回 500 | 未變 | `ConfirmTktOrderService.cs:41` 仍只檢查 status 1；:49-58 與扣款後寫 DB（約 :181-188）未變；ConfirmTktOrderRepository 無變更 |
| H-09 | 去回程一起退票只退一半；缺座位明細時我方未更新 | 未變 | ConfirmRefundTicketService 無變更 |
| H-10 | 換票後舊票作廢新票寫不進／寫入空白有效票等 | 未變 | ConfirmChangeTicketService／Repository 無變更 |
| H-11 | `/api/TRH002` 直通端點寫壞需求單、票、車次 | 未變 | TRH002Service、DapperSqlBuilder、TicketRepository、TrainRepository 無變更 |
| H-12 | `/api/TRH001` 直通端點編號與台鐵不符、每張票各建一單 | 未變 | TRH001Service、OrderRepository 邏輯無變更（OrderRepository 只改 CAST 長度） |
| H-13 | `/api/TRH003/005/007` 直通退換票不回寫我方 DB | 未變 | TRH003/005/007 Service 與 Controller 無變更 |
| H-14 | 後台編輯／送審商品後日期被清空 | 未變 | TRH101Service、ProductService、TRH101Repository 無變更 |
| H-15 | 商品修改後被打回草稿／斷掉台鐵商品對應 | 未變 | 同上，且 ProductReviewSubmitJob 無變更 |
| H-16 | 重跑日報時迄日當天不更新 | 未變 | `ReportRepository.cs:1484-1494` 刪除仍 `< @endDate`；`ReportService.cs:486` 照原迄日呼叫 |
| H-17 | 日報匯入非同一交易、出錯仍回成功、壞日期改用今天 | 未變 | `ReportService.cs:762` 仍無條件寫「成功」、`:766` 例外只轉字串、`:741` 回傳值未檢查、`:525` 等壞日期仍改用 `DateTime.Now`。小幅改善：`:480` 下載失敗判斷由 `> 0` 改 `>= 0`、`:505` 等處跳過空白行 |
| H-18 | 匯出月結 Excel 覆寫月彙總時漏掉月底最後一天 | 已修 | `ExportReport/ExportReportService.cs:252` 改傳 `monthEndExclusive`（次月 1 日），配合 `ReportRepository.cs:927` 的 `< @endDate` 已含月底；季結同步改 `:197` |
| H-19 | 季報三處金額錯誤 | 未變 | (1) `ReportRepository.cs:1020` 換票仍 `refundTktPrice = tktPrice`，`:1075-1080`（月交易）、`:1361-1366`（季交易）公式未變；(2) `:1083-1084`、`:1369-1370`、`:920-921`、`:1207-1208` 仍寫 0；(3) `:1427-1438` 仍把餘額寫到 ReportMonthTrans 季首月列。本期間改的是乘車日表的退票金額公式（`:616-621`、`:913-917`、`:1200-1204`），不屬本項 |
| H-20 | 一筆人工退票多附件即中斷當天後續佐證上傳 | 未變 | `ReportService.cs:1279-1281` CSV 仍直接串接、附件字串原樣當檔名；`:1286-1294` 不看上傳結果就寫紀錄；TrhSFTPService 只改錯誤訊息（:133） |
| H-21 | 作業金不足期間每輪再佔座位；草稿票只增不減 | 未變 | `BookingJob.cs:46` 每組 8 批、`:960-975` 失敗批次仍不取消、`:1297` S99509 仍為可重試；UpdateOverTimeTicketJob／Repository 無變更。新增的 S00451 待重試走同一模式（見 N7） |
| H-22 | 登入員工可查別組訂單、刪別組商品、刪 log 目錄 | 未變 | DbPrincipalValidator、FileViewService、ProductService 無變更；OrdersRepository 只改字串串接語法。另新增登入即可用的例外 log 檢視與 Teams 測試發送（N5、N9） |
| H-23 | 台鐵電文明文寫入 log／ApiCallLog，金鑰印到主控台 | 未變 | AesHelper 無變更；`ApiClientHelper.cs:90`（產生金鑰）、`:93-94,223-224`（明文寫 log）、`:75`、`:230`（明文寫 ApiCallLog）位置僅位移 |

## 新發現（6cf3ff9 之後引入、與上列同類）

- N1（擴大 C-01／C-04／H-05 的暴露面）：`Program.cs:230-235` 新增 `UseStaticFiles(RequestPath = "/api")`，註解說明正式區前端代理只轉送 `/api/*`。結果整個 wwwroot（含 `trh-test.html` 這種會呼叫直通 TRH API、預填 SSO 欄位的測試頁）都能經 `/api/<檔名>` 從前端網域取得。原本這些靜態頁在正式區代理下拿不到。需向維運確認代理實際規則。
- N2（同 C-03／H-03：免登入的監控 API）：`WatchServiceStatusController.cs:207-420` 新增 `TrhThrottle/Index`、`Status`、`History`、`ApiCallStats` 四支，都是 `[AllowAnonymous]`。`History` 與 `ApiCallStats` 的查詢區間上限 30 天（:269-273、:373-377），會對 ApiCallLog 做彙總查詢（`ApiCallLogRepository.cs:97-102`）。任何人都能反覆呼叫，增加 DB 負載，也能看到台鐵呼叫量與限流狀態。
- N3（同 H-05）：`appsettings.json:59` 新增 Redis 連線字串，內含密碼（已併入 H-05「變嚴重」）。
- N4（同 H-02：測試 API 沒有限定只在開發環境）：`Controllers/Test/MockIntegrationTestController.cs:55-621` 有 10 支 `[AllowAnonymous]` 測試 API，沒有限定環境。它們只用檔內的假物件，不碰真 DB／台鐵／Redis，風險低；但 `throttle/redis-auto-recovery` 每次呼叫會等 11 秒，可被拿來大量佔住請求。
- N5（同 H-22 與 H-02）：`Controllers/Test/TeamsNotificationTestController.cs:55-87` 的 `send-sample` 讓任何登入員工都能透過設定檔中的 Teams webhook 發送告警卡片，沒有限定環境，正式區會發到正式頻道。
- N6（同 C-05）：新排程 `TrhThrottleAlertJob`（`TrhThrottleAlertJob.cs:43`）可經免登入的 ExecuteJob 觸發，會發 Teams 告警（同一規則 15 分鐘內只發一次，影響有限）。
- N7（同 H-21：待重試沒有退避與上限）：`BookingJob.cs:274-282,350-358` 新增 S00451（尚未開賣）待重試：status 6、finishAt 為 NULL，下一輪立即重撿，沒有退避也沒有次數上限。開賣前每一輪都會把所有候選車次重打一次 TRH001。這個情況不會佔住座位，但會持續消耗台鐵呼叫額度。
- N8（加重 C-10，推測）：`DependencyInjection.cs:237-248` 的重試條件新增台鐵回 S00450。重試會用同一份請求（同一交易序號）再送一次。若台鐵對 S00450 的請求已登記序號，重送可能得到 S10120，被誤判為失敗。實際行為需向台鐵確認。另外，限流等待現在落在每次嘗試的 5 秒逾時內（`TrhThrottleHandler.cs:23`、`DependencyInjection.cs:276,281`）。限流排隊越久，留給實際通訊的時間越短，逾時後以同一序號重送的機會也越高。
- N9（同 H-22／H-23）：`Controllers/Logging/ExceptionLogViewerController.cs:53-122` 讓任何登入員工都能列出、查詢、下載伺服器上的例外 log 原始檔（路徑參數已驗證，`ExceptionLogViewerService.cs:180-193`）。目前沒有角色限制；例外內容可能含台鐵電文片段，這一點需確認。
