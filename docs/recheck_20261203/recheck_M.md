# 1.3 中（M）問題複查：6cf3ff9 → bf36f18

範圍：docs/CODE_REVIEW_ISSUES_20261127.md 第 487～893 行（M-01～M-30，含 M-21a～i）。
路徑皆相對於 `server_repo/LionTech.InAPI.CENTCTRLAPI/`，行號為 bf36f18。「檔案未變更」表示該問題涉及的檔案在兩個 commit 之間沒有任何差異，已確認原程式仍在。

計數：已修 1／部分修 5／變嚴重 1／未變 31／已不適用 0（共 38 項）

| 編號 | 原問題（一句） | 狀態 | 證據（bf36f18） |
|---|---|---|---|
| M-01 | 上傳退票證明的票號可含路徑字元，檔案寫到上傳目錄外 | 未變 | `UploadRefundDocService.cs`、`UploadfileService.cs`、`ConfirmRefundTicketRepository.cs` 檔案未變更（行號同原文 13-35、113-150、90-97） |
| M-02 | 圖片上傳不限類型、可上傳 SVG、同名覆蓋別人商品圖 | 未變 | `UploadfileService.cs:63,87-175`、`CommonController.GetFileController.cs:15-17,59-68` 檔案未變更；Program.cs 仍無 nosniff／CSP |
| M-03 | 連台鐵 SFTP 不核對主機金鑰 | 未變 | `TrhSFTPService.cs:154,277,349,399,463,511,547` 仍直接 `new SftpClient(...)`；全專案搜尋 `HostKeyReceived`／`Fingerprint` 0 筆；`WatchDogService.cs:717` 同 |
| M-04 | 取電子車票與排程手動觸發只檢查員編有填 | 未變 | `appsettings.json:102-103,108-109` 兩組 IpWhitelist／EmployeeWhitelist 仍為空；`ExternalCallerAuthPolicy.cs`、`JobAuthPolicy.cs` 檔案未變更 |
| M-05 | 正式環境開著 Swagger、測試頁與免登入測試 API | 變嚴重 | `Program.cs:189-226` Swagger 仍無環境判斷；新增 `Controllers/Test/MockIntegrationTestController.cs:55-621` 10 支 `[AllowAnonymous]` 測試 API（無環境限制）；新增 `Program.cs:232-235` 以 `/api` 前綴再掛一次 wwwroot，正式區反向代理只轉 `/api/*`，因此 trh-test.html、trhSFTPConsole.html 等測試頁變成可經正式網域取得；`AllowedHosts` 仍為 `*`（`appsettings.json:24`） |
| M-06 | 建單申請人可填別人、張數可負數、車次截斷 | 未變 | `CreateRequestService.cs`、`CreateRequestRequest.cs`、`RequestLegRepository.cs` 檔案未變更 |
| M-07 | 未審核完成的商品也能開需求單 | 未變 | `CreateRequestService.cs:180-204`、`ProductRepository.cs:172-180` 檔案未變更 |
| M-08 | 對外建單分批劃位失敗不釋放座位、單卡在待確認購票 | 未變 | `CreateTktOrderService.cs` 檔案未變更；`ConfirmTktOrderService.cs` 只多帶 `seatNo`（:160），確認條件不變 |
| M-09 | 儲存商品無交易，中途失敗說明段落遺失 | 未變 | `TRH101Repository.cs`、`ProductService.cs`、`TRH101Service.cs`、`TRH102Service.cs` 檔案未變更 |
| M-10 | 已訂張數以旅客序號去重而嚴重少算 | 部分修 | `QueryBookingTimeAndBookedCountRepository.cs:38-47` 改以 (bookOrdrNo, direction, passengerSeq) 去重，跨單少算已修；但 `:45` 仍計入 7 已取消、8 已退票、24 取消等不佔座位狀態，會多算 |
| M-11 | 編輯影音台鐵回失敗時多插一筆重複資料 | 未變 | `TRH103Service.cs`、`TRH103Repository.cs` 檔案未變更 |
| M-12 | 無組別需求單取消 500；TRH001 直通單明細 500 | 未變 | `CancelRequestService.cs:66` 仍 `entity.applicantTeamId.Equals(...)` 無空值處理；`QueryRequestDetailsService.cs` 只改 getCnt 拆去回程（:58-59），`GetTrainPreferences(trainPrefer)` 仍傳入可能為 null 的物件 |
| M-13 | 可販售車站同步排程不寫車站表卻記成功 | 未變 | `QuerySellingStaSyncJob.cs`、`SchedulerRunner.cs`、`TRH105Service.cs` 檔案未變更 |
| M-14 | 台鐵不穩時 TRH002 重試佔住名額，訂票排程停擺最長 30 分 | 部分修 | 限流改由 `Infrastructure/HttpClients/Handlers/TrhThrottleHandler.cs:23` 在 retry handler 內層逐次取得額度（`DependencyInjection.cs:205` 先掛 resilience、`:281` 再掛 throttle），重試等待不再佔名額，且全部 14 個 TRH client 共用同一限流；BookingJob 的 `_trhApiThrottle` 已移除、註解已更新。剩：`DependencyInjection.cs:121-122` TRH002 仍重試 200 次／1800 秒，`BookingJob.cs:1459` 仍未把 `ct` 傳入台鐵呼叫 |
| M-15 | 交易提交失敗時原始錯誤被蓋掉、不留紀錄 | 未變 | `Infrastructure/Persistence/TransactionExecutor.cs` 檔案未變更 |
| M-16 | 交易錯誤紀錄存明文 SQL 參數、呼叫紀錄存 SSO sessionId | 未變 | `TransactionExecutor.cs:98-105`、`SerpVerificationAPI.cs:41` 檔案未變更 |
| M-17 | 流水號超過 99,999 後無法建單 | 已修 | `RequestRepository.cs:97`、`OrderRepository.cs:35` 改為 `CAST(... AS VARCHAR(10))` 再取 `RIGHT(...,5)`，不再溢位出錯。附帶：末 5 碼改為循環，唯一性改靠日期前綴，單日超過 10 萬筆才會撞號；未加接近上限告警 |
| M-18 | CORS 放行 localhost 與全部內網 IP 並允許帶 cookie | 未變 | `Program.cs:27-83` 未變（31 `SetIsOriginAllowed`、43 localhost 放行），`:227` 套用 |
| M-19 | 免登入 RefreshDog 觸發台鐵 API／SFTP／Teams 並回傳 SFTP 主機與帳號 | 未變 | `WatchServiceStatusController.cs:74-75` 仍 `[AllowAnonymous]`；`WatchDogService.cs:732` 仍回傳 Host／Port／Username；`:675-677` 上傳／下載／刪除結果仍未檢查、遠端刪除仍只刪本機檔（`:678-681`、新增的 finally `:695-703` 也只刪本機）。另 `WatchServiceStatusController.cs:86` 出錯時改回傳 `ex.Message` |
| M-20 | 登入無絕對上限、無法強制登出、GET 登入與系統代碼不驗 | 未變 | `CommonController.SerpSingleSignOn.cs`、`SerpSingleSignOn.cs`、`AppCookieAuthenticationEvents.cs`、`DbPrincipalValidator.cs` 檔案未變更；`Program.cs:146-161` cookie 設定未變 |
| M-21a | 跨年補跑季報查錯年份；2026Q4 不含 10 月 | 未變 | `ReportService.cs:854-890` 季別仍用 `DateTime.Now.Year`，`:865-867` 仍把 2026Q4 起日設為 11/1；`:395-414` 檔名仍取資料月份；`:1562` 週報起日仍 2026-10-29 |
| M-21b | 非 1 號起日跑月報造成季報重複計票 | 未變 | `ReportService.cs:796-807` 迴圈起點仍為原始起日、未校正為 1 號；`ReportRepository.cs:977` 月彙總日期仍＝起日；`:1268-1275` 季報讀月彙總 |
| M-21c | 人工退票待審期間連續 6 天重送台鐵 | 未變 | `ReportService.cs:1237` 預設起日仍往前 6 天，`:1260-1300` 每天重產同名檔並上傳，無「已送」紀錄；`ReportController.cs:188` 日報匯入仍順帶執行 |
| M-21d | 季結 Excel 人工退票金額幾乎永遠 0 | 未變 | `ReportRepository.cs:1542-1555` 仍只取 `tktSeatStatus = 99`；`ExportReportService.cs:201,215-217` 仍以此加總 |
| M-21e | 應計票款、退票金額在各報表算法不一 | 部分修 | 乘車日一側已一致：`ReportRepository.cs:618-623`（日彙總）與 `:913-917`（月彙總）同為「手續費＋換票原票價(6)＋退票 finalPrice(8)」，季彙總 `:1200-1204` 亦同。剩：交易日日彙總 `:738-739` 仍只算 refundTktPrice，月彙總 `:1074-1079` 仍為四項，兩者不一致；應計票款月 CSV（`ReportService.cs:823,847` 票價＋手續費）與查詢畫面（`ReportRepository.cs:1693` 票價－退票＋手續費）仍不同；新公式是否符合業務定義仍待確認 |
| M-21f | 內部每日明細原票號猜錯 | 未變 | `ReportRepository.cs:462-467,563-568` 仍取同台鐵訂單第一張 status 6 票 |
| M-21g | 季初補產上一季週報只涵蓋前幾天 | 未變 | `ReportService.cs:1571-1572` 仍「本季起迄往前推 3 個月」，`:1597-1599` 使用之 |
| M-21h | 報表監控固定日期假警報；11～21 號漏查日報檔；空檔讀取出錯 | 部分修 | (1) `ReportService.cs:1397-1404`（commit 789b62a）改為檢查上個月：3 號月 CSV 與 11～13 號月彙總假警報已修；但 `:1461-1474` 21～23 號季彙總仍以上個月區間查，季彙總日期記在上一季季初，仍必定假警報；`:1399` 條件 `Day >= 1` 恆真，else 分支成死碼。(2) `:1088-1098` 11～21 號仍以 `MakeUploadReportFile` 覆蓋日報檔清單。(3) `:1031-1036` 等處 `lines.Length <= 0` 後仍讀 `lines[0]` |
| M-21i | 回覆檔一行格式錯就停；駁回票被寫退款金額 | 未變 | `ReportService.cs:1328-1332` 欄數不符仍 `break`，`:1356` 退款時間空白仍給 0001-01-02；`ReportRepository.cs:1637-1665` 仍不分核准／駁回／補件一律覆寫退款欄位 |
| M-22 | 報表同時跑兩次資料重複 | 未變 | `ReportRepository.cs:32,144,220,328,573,637,753` 仍為「不存在才新增」；無唯一限制、無排程鎖 |
| M-23 | 台鐵回座位數少於送出人數仍算已訂到 | 未變 | `BookingJob.cs:1220-1224,1330-1333` 仍以 `seats[i]` 對 `unit[i]`，無張數一致檢查（本次 BookingJob 變更為 S00451 待重試與愛心票排序，未碰此段） |
| M-24 | 商品送審寫回失敗或被拒時無限重送 | 未變 | `ProductReviewSubmitJob.cs`、`TRH101Service.cs` 檔案未變更 |
| M-25 | 圖片上傳失敗仍送審；同名檔跳過不傳 | 未變 | `TrhSFTPService.cs:158` 仍 `if (!client.Exists(remoteFile))` 才上傳；`ProductService.cs`、`ProductReviewSubmitJob.cs` 檔案未變更 |
| M-26 | 月報缺月時季報少一個月 | 未變 | 季 CSV（`ReportService.cs:892-893`）與季結 Excel（`ExportReportService.cs:197-199`）仍讀月彙總，重算的仍是季彙總；附帶：`ExportReportService.cs:252` 月結 Excel 重算月彙總時改傳 exclusive 迄日，不再漏最後一天 |
| M-27 | 寫執行紀錄失敗時排程鎖卡 30 分 | 未變 | `SchedulerRunner.cs`、`ScheduledJobStateRepository.cs` 檔案未變更 |
| M-28 | 下載台鐵報表中斷時本機檔被清空 | 未變 | `TrhSFTPService.cs:288-289`（先寫空字串再 Truncate）、`:479`（`FileMode.Create`）未變。`ReportService.cs:505-508` 等匯入迴圈新增跳過空白行，但不影響檔案被清空 |
| M-29 | 明天、後天出發照收並建單 | 未變 | `CreateTktOrderService.cs:424` 仍 `<= DateTime.Now.Date`；`CreateRequestService.cs` 檔案未變更 |
| M-30 | 輸入未檢核只回 500；日期亂填觸發約 300 萬次 SFTP 查詢 | 部分修 | `ReportService.cs:461,469` 日報匯入、`:793-794` 月季報匯出、`:1414-1417` 月季報檢查，日期格式錯時不再落到 0001 年，改用預設區間，300 萬次情境已消失；`:1484-1507` 人工退票月查詢新增 refundMonths 必填／上限／格式檢核。剩：格式錯仍默默改用預設值而非回 400；合法但很早的起日（如 2000-01-01）仍無天數上限，`ImportTrhDailyReport` 與順帶的 `ExportTrhReportManualRefund`（`:1260`）會逐日跑上萬天；`CheckReportEDI:1014-1015` 仍預設 Now；DTOs 與 `ModelValidationSetup.cs` 未變更 |

## 新發現（6cf3ff9 之後引入，位於上述問題附近）

1. 免登入測試 API 增加（M-05 同類）：`Controllers/Test/MockIntegrationTestController.cs` 10 支 POST 皆 `[AllowAnonymous]`，沒有限定開發環境。程式註解說明只用假 Repository 與記憶體限流，不碰 DB、台鐵、Redis，實際影響小；但部分情境會等待約 10 秒冷卻，任何人可反覆呼叫佔用執行緒。
2. wwwroot 整包經 `/api` 前綴對外（M-05 同類）：`Program.cs:232-235` `UseStaticFiles(RequestPath="/api")` 讓 trh-test.html、trhSFTPConsole.html、exceptionLogView.html、trhThrottleStatus.html 等頁面可經正式區反向代理取得。頁面本身不帶資料，但等於公開了測試與維運介面與其呼叫的 API 清單。
3. 免登入監控 API 增加（M-19 同類）：`WatchServiceStatusController.cs` 新增 `/api/Watch/TrhThrottle/Index`、`/Status`、`/History`、`/ApiCallStats` 皆 `[AllowAnonymous]`。`History`、`ApiCallStats` 每次呼叫都會對 ApiCallLog 做最長 30 天的分組統計（`:291`、`:391`），任何人可反覆呼叫加重 DB 負載，也能看到各電文呼叫量與成功率。這些端點與 `RefreshDog`（`:86`）出錯時都把 `ex.Message` 回給匿名呼叫者。
4. 交易日明細查詢可能出現重複列（報表）：`ReportRepository.cs:843-849` 新增 `LEFT JOIN Ticket ON re.extOrderNo = tk.extOrderNo AND re.traOrderNo = tk.traOrderNo`，沒有用 `seatUUID`。同一 extOrderNo＋traOrderNo 有多張票時（愛心／愛陪成對單元、同批劃位，以及換票後原票與新票共用台鐵訂單號），每筆明細會乘上票數，查詢畫面列數與金額加總都會變多。推測：重複程度取決於實際 extOrderNo 的共用情形。
5. 監控日期判斷的死碼（M-21h 附近）：`ReportService.cs:1399` `today.Value.Day >= 1` 恆為真，`:1405-1410` 的「前兩個月」分支永遠不會執行，註解寫的「11 號前／後」與實際行為不符。21～23 號的季彙總檢查也因此一直用上個月區間，見 M-21h。
