# server_repo 全面程式檢查（2026-11-26）

- 範圍：`server_repo/LionTech.InAPI.CENTCTRLAPI`，`testing` 分支，只讀程式碼，沒有 build 或執行。
- 做法：分成五個區塊平行審查：排程／需求單、對外訂票／票務、報表／檔案／SFTP、安全／基礎設施、SQL／持久層。重複的發現已合併。
- 信心：
  - **✔ 已抽驗**：我親自讀過程式碼確認。
  - **確認**：審查時沿著呼叫鏈讀過。
  - **推測**：程式路徑成立，但依賴執行環境或 DB 定義。
- 路徑相對於 `LionTech.InAPI.CENTCTRLAPI/`。
- 機密只列位置，不寫值。
- 架構面問題見 [OPTIMIZATION_BACKLOG.md](../OPTIMIZATION_BACKLOG.md)。

---

## P0：未登入就能影響正式資料或系統（建議立即處理）

> 根因：`Common/Auth/TrhAllowAnonymousConvention.cs:52` 用 `StartsWith("TRH")` 判斷免驗證，加上 appsettings `Auth:AnonymousControllers` 和散落各處的 `[AllowAnonymous]`。
> 建議改成「明確列出免驗證端點」的白名單，其他一律需要驗證；對外端點加上呼叫端驗證（API key、IP、簽章）。

| # | 位置 | 問題 | 信心 |
|---|---|---|---|
| S1 | `Controllers/TrhSFTP/TrhSFTPConsoleController.cs:34-155`、`Application/Services/TrhSFTP/TrhSFTPConsoleService.cs:69-108` | SFTP 主控台全部匿名（名稱以 Trh 開頭，被前綴規則放行，每個 action 也標了 `[AllowAnonymous]`）。帶 `environmentCode=PROD` 就能對**台鐵正式區** SFTP 列目錄、下載、覆蓋上傳（500MB）、遞迴刪除目錄。上傳和下載整份讀進記憶體，也可以拿來做 DoS。`/api/test/sftp/upload`（`TRHSftpTestController`）同樣匿名 | ✔ 已抽驗 |
| S2 | `Controllers/WatchDog/WatchServiceStatusController.cs:86-108`、`Application/Services/WatchDog/WatchDogService.cs:878` | `/api/Watch/ReadLogFileName`、`DownloadLogFileName` 匿名，而且 `filename` 直接 `Path.Combine`，沒有檢查路徑。用 `../` 或絕對路徑可以讀主機上任意檔案（appsettings、含個資的 log） | ✔ 已抽驗 |
| S3 | `WatchServiceStatusController.cs:140-180`、`WatchDogService.TransactionErrorLog.cs:49-117` | TransactionErrorLog 的 Replay、Resolve、List 匿名；Replay 不檢查狀態，可以重複執行 INSERT/UPDATE；Resolve 可以偽造處理人，把錯誤標成已結案 | 確認 |
| S4 | `Controllers/TRH001`～`TRH007`、`TRH101`、`TRH103` | 訂位、確認、取消、退票、換票等台鐵電文的 proxy 全部匿名，任何人都能用公司身分操作真實訂單 | 確認 |
| S5 | `Controllers/InApi/**`（appsettings `AnonymousControllers` 含 `InApi`） | CreateTktOrder、ConfirmTktOrder 匿名，而且沒有任何呼叫者檢查（只有 GetETicket 呼叫 `IExternalCallerAuthPolicy`），可以匿名佔位、付款確認 | 確認 |
| S6 | `Controllers/Tickets/Actions/GetETicketController.cs:13`、`GetETicketService.cs:48-77` | 電子車票匿名，沒有檢查擁有權；單號 `REQ-yyyyMMdd-NNNNN` 是連號，可以逐一枚舉下載所有旅客的車票 PDF（個資）。`ExternalApi:IpWhitelist`／`EmployeeWhitelist` 都是空陣列，等於沒有檢查 | 確認 |
| S7 | `Controllers/Report/ReportController.cs:182`、`Application/Services/Report/ReportService.cs:461,486` | `ImportTrhDailyReport` 匿名；`startDate` 格式錯誤時退回西元 0001 年，會從 0001 年起逐日查 SFTP（約 300 萬次），再刪除這段期間尚未核准的日報資料。`ExportTrhReport`（:776）有同樣的退回邏輯 | ✔ 已抽驗 |
| S8 | `Controllers/Common/Actions/CommonController.GetFileController.cs:16,40-45` | `GetFile` 匿名，卻能取得 `RefundDoc`（退票證明）、`ReportWeeklyCsv`（檔名可預測，內容含員編和金額） | 確認 |
| S9 | `Controllers/Schedule/Actions/ScheduleController.ExecuteJob.cs:10-28`、`Infrastructure/Auth/JobAuthPolicy.cs:38-42` | Schedule 匿名，帶 `source=Edi` 就略過所有檢查，可以任意觸發 Booking 等 job（用的是 GET，CSRF 或爬蟲也能觸發）；`source` 填非法值會在 `Enum.Parse` 回 500 | 確認 |
| S10 | `Application/Services/UploadfileService.cs:113-165`、`ProductController.cs:112-136` | 商品圖上傳沒有限制副檔名和內容，可以傳 `.svg`/`.html`，再透過匿名 `GetFile` 以 inline 方式回傳，造成同源的 stored XSS。用 client 端的原檔名搭配 `FileMode.Create`，會互相覆蓋。檔名格式不符時 `Convert.ToInt64`、`Substring(-1)` 會拋例外，留下孤兒檔 | 確認 |

### 機密（只列位置，建議輪換）
- `appsettings.json:83`：SFTP 密碼（同一行的註解另含正式區密碼）。
- `appsettings.json:91,97`：Teams／Power Automate webhook URL。
- `appsettings.json:101,104`：加密後的連線字串。
- `Application/Services/TrhSFTP/TrhSFTPConsoleService.cs:29,33`：寫死的 SIT／PROD SFTP 帳號密碼，作為讀不到設定時的後備值。
- `Infrastructure/HttpClients/Security/AesHelper.cs:94`：每次都用 `Console.WriteLine` 印出明文 AES 工作金鑰；ApiCallLog 又存了密文和 IV，所以拿到 stdout 就能解出電文 ✔ 已抽驗。`ApiClientHelper.cs:90,218` 以 Information 等級把明文 request／response 寫進 log（含 qrCode、tktNo、customerId）。

---

## P1：訂票／退換票的資料一致性（會造成台鐵與 DB 不一致、重複購票）

| # | 位置 | 問題 | 信心 |
|---|---|---|---|
| B1 | `Application/Services/Schedule/Jobs/BookingJob.cs:143` | 外層 `catch (Exception)` 沒有排除 `OperationCanceledException`（內層 :319 有排除）。本輪 3 分鐘時限一到，或 HttpClient 逾時，單據就被永久標為 status=4（之後不會再被撿起）。若台鐵已確認出票，DB 仍是失敗；Stage1 已劃位的座位也不會被 TRH003 取消 | ✔ 已抽驗 |
| B2 | `BookingJob.cs:32,108,1401-1404`、`RequestRepository.cs:185,266,276` | 鎖 5 分鐘就會被回收，但 `CallTrh002Async` 沒有把取消訊號（ct）傳下去，TRH002 最長可以跑 1800 秒。另一個 run 回收後重新撿起同一張單，就會重複購票。`MarkResultAsync` 等更新沒有 `AND lockedBy=@runId` 條件，兩個 run 會互相覆寫結果 | ✔ 已抽驗（ct 未傳） |
| B3 | `BookingJob.cs:884-890` | Stage2 用 `Task.WhenAll` 一次送出多批，只要一批拋例外，其他已成功批次的結果就收不到，gotCnt 沒有累加，最後 status=4，實際上卻已買到票 | 確認 |
| B4 | `Infrastructure/DependencyInjection.cs:77-228`、`ApiClientHelper.cs:121` | TRH001、TRH005、TRH007 這些會改變台鐵端狀態的電文，和查詢類共用同一套重試設定（單次 5 秒、10 次），每次重送同一組交易序號。第一次其實成功、只是回應太慢時，重試會收到 S10120／S10119，被當成失敗，於是台鐵和 DB 對不上。TRH002 是同一類問題（已知） | 確認 |
| B5 | `Application/Services/Request/CancelRequestService.cs:58,107`、`RequestRepository.cs:77,176,276` | 取消時讀取用 `NOLOCK`，沒有 UPDLOCK，`UpdateAsync` 也沒有 `WHERE status=2`。BookingJob 可以插進中間撿單，結果「單據顯示已取消，票卻訂出」。註解的前提「status=2 代表從未處理」也不成立（BookingJob.cs:352 在去程已訂到時也會設成 2） | 確認 |
| B6 | `Infrastructure/Repositories/InApi/ConfirmTktOrder/ConfirmTktOrderRepository.cs:61-67,142-146,196-205` | `VaildRequestStatusRes` 用 Request JOIN Order 後 `QuerySingleOrDefault`，有多筆 Order（去回程、候選車次）時拋例外（這段查詢也沒帶入外部交易）。`GetRequestTicketNeed`／`UpdateTicketNeeds` 沒有帶 `direction`，gotCnt 會加錯列 | ✔ 已抽驗 |
| B7 | `Application/Services/InApi/CreateTktOrder/CreateTktOrderService.cs:61,83-229` | 需求單先 commit，之後才逐批呼叫 TRH001。中途失敗時不會取消已成功的批次，台鐵端的保留和 DB 的孤兒票都留著。DB 寫入失敗時，單據停在 status=1 | 確認 |
| B8 | `ConfirmTktOrderService.cs:41-58,104` | 第 50 行先 `FirstOrDefault().bookOrdrNo`，之後才檢查是否為空。中斷後重試會 NRE，單據停在 1。TRH002 逾時時沒有對帳，也沒有防止並發的鎖。`sellingWindow="Test"` 寫死（已知） | 確認 |
| B9 | `Application/Services/Tickets/ConfirmChangeTicket/ConfirmChangeTicketService.cs:55-83,113` | 去回程逐張呼叫 TRH007，沒有交易，回程狀態也沒檢查，可能只換了去程，之後永遠無法重試。`seatDetails` 為空時，仍然寫入空票號、金額為負的票，接著 NRE。新票沒有寫入 `exchangeDeadline` | 確認 |
| B10 | `Application/Services/Tickets/ConfirmRefundTicket/ConfirmRefundTicketService.cs:46-102` | 逐張退票，只看去程資格。去程退成功、回程失敗後，回程就無法再系統退票。`seatDetails` 為 null 時 NRE，台鐵已退票，DB 仍是 5 | 確認 |
| B11 | `BookingJob.cs:307-311,908-920` | S99509（作業金不足）沒有上限也沒有間隔地重試，每一輪都重新 TRH001，在 30 分鐘內累積多份座位保留 | 確認 |
| B12 | `Infrastructure/Throttling/ITrhApiThrottle.cs:25-35`、`BookingJob.cs:1397-1404` | 限流許可在整個重試期間都被佔著，8 個卡住的 TRH002 就會讓全系統的台鐵呼叫停擺。註解寫 20/20，程式實際是 8/8 | 確認 |
| B13 | `Infrastructure/Persistence/TransactionExecutor.cs:58-62,79-83` | catch 裡的 `Rollback()` 沒有包 try。遇到 deadlock 或連線中斷時，Rollback 拋出的例外會蓋掉原始例外，TransactionErrorLog 剛好在最需要的時候漏記 | 推測 |
| B14 | `BookingJob.cs:1131` | bookOrdrNo 在 commit 前就被快取；交易回滾後，同一輪的後續批次會引用不存在的訂單 | 推測 |
| B15 | `RequestRepository.cs:97`、`OrderRepository.cs:35` | `Request.reqOrdrNo`（`REQ-yyyyMMdd-NNNNN`，取自 `dbo.seq_Request`）與 `Order.bookOrdrNo`（`BK-yyyyMMdd-NNNNN`，取自 `dbo.seq_Order`）的後五碼，都用 `CAST(NEXT VALUE FOR seq AS VARCHAR(5))` 產生。DB 確認：兩個 sequence 都是 bigint、不循環、全域遞增，程式也沒有按日重置。實測 sequence 值到 100,000 時發生錯誤 8115（Arithmetic overflow），**累計滿 10 萬筆之後，該表就無法再新增**（修改說明見 [HOTFIX_20261126.md](HOTFIX_20261126.md)）。`Order` 會先到上限：每張需求單會產生多筆訂單。本機目前 `seq_Request` 809、`seq_Order` 928；正式區請另外查目前值。DB 欄位本身另有預設值，寫法是 `RIGHT(N'00000'+CONVERT(nvarchar(10), NEXT VALUE FOR …), 5)`，不會溢位；但程式在 SQL 內自行組出單號再明確寫入，不會用到 DB 預設值，問題在程式端 | ✔ DB 確認 |

---

## P2：報表正確性

| # | 位置 | 問題 | 信心 |
|---|---|---|---|
| R1 | `Application/Services/Report/ExportReport/ExportReportService.cs:252`、`:197` | 匯出對帳報表時，月／季彙總傳入的結束日是 `…EndExclusive.AddDays(-1)`，但 SQL 是 `< @endDate`，所以月彙總漏該月最後一天、季彙總漏該季最後一天，並以 MERGE 覆寫 `ReportMonthBording`／`ReportQuarterBording` 原本正確的列。月結 Excel 本身讀日彙總，數字正確；錯的是之後讀 `ReportMonthBording` 的季結 Excel 與送台鐵的 `TRH_SALES_QUARTERLY`。修改說明見 [HOTFIX_20261126.md](HOTFIX_20261126.md) | ✔ 已抽驗 |
| R2 | `ExportReportService.cs:197` | 季結寫入的是 ReportQuarterBording，但季報實際讀的是 ReportMonthBording；某個月沒跑過月彙總時，季報那個月就是 0 | 確認 |
| R3 | `ReportService.cs:486-746`、`ReportRepository.cs:1468-1487` | 日報匯入：(a) 格式錯誤訊息在 :746 被覆寫成「成功」；(b) PERF／TRANS 的前綴判斷沒有用 else-if，DETAIL 檔會被誤判；(c) 先刪除再逐行 insert，沒有交易，中途失敗資料就殘缺（每行一次往返，也是 N+1）；(d) 刪除不含結束日、insert 有 `IF NOT EXISTS`，重跑單日時台鐵更正過的資料進不來 | 確認 |
| R4 | `Application/Services/Report/ExportDailyReportCsv/ExportDailyReportCsvService.cs:51-105` | 乘車日和交易日報表的檔名前綴可能對調（和匯入端的命名相反）；CSV 沒有防公式注入，ReportService 手刻的 CSV 連逗號都沒跳脫 | 推測 |
| R5 | `Infrastructure/Repositories/Request/QueryBookingTimeAndBookedCount/QueryBookingTimeAndBookedCountRepository.cs:33-38` | 已訂張數用 `COUNT(DISTINCT passengerSeq)` 計算，但 passengerSeq 只在單一需求單內唯一，跨單會少算；條件也把已取消（24）和落選草稿（23）算進去 | 確認 |

---

## P3：其他功能錯誤

| # | 位置 | 問題 | 信心 |
|---|---|---|---|
| F2 | `Application/Services/Schedule/Jobs/UpdateOverTimeTicketJob.cs:89,109`、`UpdateOverTimeTicketRepository.cs:81,133` | 狀態條件錯誤（Request 用 status=1、Train 用 25，程式判斷的卻是 26，草稿實際是 23），這個 job 幾乎不會生效；也沒理會 ct | 確認 |
| F3 | `Application/Services/TrhSFTP/TrhSFTPService.cs:98,155-187`、`ProductService.cs:265-292` | `UploadToSFTP` 永遠回傳空字串，SFTP 上傳失敗時照樣送出 TRH101；遠端已有同名檔時直接 skip，新圖不會更新；錯誤訊息會串到後面的檔案 | 確認 |
| F4 | `DTOs/Request/CreateRequest/CreateRequestRequest.cs:120`、`Application/Services/Request/CreateRequestService.cs:131-275`、`CreateTktOrderService.cs:41-80` | 票種需求檢核不足（根因見 V1）：<br>(a) **建需求單時票種重複**：`CreateRequestService.cs:275` 在交易內逐筆寫入；DB 確認 `PK_RequestTicketNeed` 為 (reqOrdrNo, direction, psgrType)，重複會違反 PK。交易回滾，不留殘資料，但前端收到的是 500「伺服器錯誤」而非 400 驗證錯誤，看不出原因，還會寫一筆錯誤 log。<br>(b) **建需求單時張數為負**：只檢查總張數 > 0，例如 `[{1,3},{2,-1}]` 可以通過，**回傳成功**，DB 存入負的需求張數，後續訂票判斷失真。<br>(c) **對外建單（CreateTktOrder）時張數為負**：需求單先 commit，之後 `Enumerable.Repeat` 拋例外，回 500，留下 status=1 的孤兒需求單；全部為 0 時回傳成功但沒有訂位；張數極大時連打大量 TRH001。<br>(d) 乘車日只擋當天，但台鐵規格是「當天及近 2 日」都不可訂（SY0042） | 確認（PK ✔DB） |
| F5 | `Application/Services/Tickets/UploadRefundDoc/UploadRefundDocService.cs:31-35` | 新檔名丟掉了序號；同一秒上傳的第二份退票證明會覆蓋第一份 | 確認 |
| F6 | `Application/Services/Utility/AvailableSeatService.cs:20-35` | 查詢當日餘座時，區間起點可能落在過去（台鐵規格要求未來時間）；`ParseExact` 格式錯誤時回 500 | 推測 |
| F7 | `Infrastructure/Repositories/Tickets/ConfirmChangeTicket/ConfirmChangeTicketRepository.cs:65,90-97`、`ReportRepository.cs:1573` | `SystemCodes.codeValue`（varchar）和 int 比較（`Ticket.psgrType` 是 tinyint、`refdReason` 是 int）。DB 確認：`TRHErrorCode` 的 103 筆 codeValue 全是非數字，所以前提成立；但在本機實際執行這三段查詢都沒有出錯（執行計畫先套用了 codeType 過濾）。是否出錯取決於執行計畫，屬潛在風險；建議改成字串比較或用 `TRY_CAST` | DB 確認前提，本機未重現 |
| F8 | `Application/Services/TrhSFTP/TrhSFTPService.cs:286-296` | 下載前先把本機檔清空，下載中途失敗時，原本正確的報表檔就毀了 | 確認 |
| F9 | `ProductService.cs:276`、`ProductReviewSubmitJob.cs:83` | `File.OpenRead` 開出的 stream 沒有 Dispose，file handle 洩漏 | 確認 |
| F10 | `Application/Services/Schedule/SchedulerRunner.cs:35-44` | `BeginAsync` 在 try 之外，失敗時 Job 級鎖要等 30 分鐘逾時才釋放 | 確認 |
| F11 | `OrdersRepository.cs:262`、`RequestRepository.cs:62`、`QueryRequestListRepository.cs:156`、WatchDog `GetTransactionErrorLogs` | 分頁排序鍵不唯一，翻頁時可能重複或遺漏；OrderList 的 CASE 寫法無法使用索引；pageIndex=0 時 OFFSET 為負，SQL 報錯 | 確認 |

---

## 橫向問題：輸入檢核

| # | 位置 | 問題 | 信心 |
|---|---|---|---|
| V1 | `DTOs/**`、`Common/ModelValidationSetup.cs`、各 Service | **機制正常**：所有 controller 都有 `[ApiController]`，DTO 上的檢核屬性不合格時會自動回 400，`ModelValidationSetup` 統一回應格式。<br>**規則覆蓋不完整**：<br>• `CreateRequestRequest` 的 `TicketNeed.tktCnt` 沒有範圍；`oBoardingDate`／`rBoardingDate` 是字串，沒有檢查日期格式；`ticketNeedList` 沒有檢查重複。<br>• 以下 request DTO 完全沒有檢核屬性（粗略統計）：`Report/ReportRequest`、`Common/FileView/FileViewRequest`、`Common/TrhSFTP/*`、`Tickets/ConfirmRefundTicket/ConfirmRefundTicketRequest`、`Tickets/QueryRemainSeats/QueryRemainSeatsRequest`、`Utility/AvailableSeat/AvailableSeatInput`、`Common/WatchDog/WatchDogRequest`、`Tickets/UploadRefundDoc/UploadRefundDocRequest`。其中多個是匿名端點（見 P0）。<br>**規則分散**：一部分寫在 DTO 屬性，一部分在 Service 手寫 if（例：`CreateRequestService.cs:131-213` 檢查總張數、重複車次、愛陪票數量），要兩邊都讀完才知道擋了什麼。Service 內的檢查晚於寫入時，會留下殘資料（F4(c)）。F4、F6、S7、S9、F11 的根因都是這點 | 確認 |

---

## P3：安全強化（非立即可利用，或需特定前提）

| # | 位置 | 問題 |
|---|---|---|
| H1 | `Controllers/Common/Actions/CommonController.SerpSingleSignOn.cs:16-22`、`Application/Services/SerpVerification/SerpSingleSignOn.cs:26-45` | SSO 沒有固定 `systemId`，也沒有角色檢查，任何 SERP 子系統的 session 都能登入；sessionId 放在 GET query，被整串寫進 ApiCallLog；用會建立 session 的 GET 也有 login CSRF |
| H2 | `Infrastructure/Auth/DbPrincipalValidator.cs:25-43` | `IsStillValidAsync` 永遠回傳 true，cookie 無法撤銷，搭配滑動續期等於永久有效 |
| H3 | `Program.cs` | 沒有 `UseForwardedHeaders`，在 K8s ingress 後面 IP 白名單會失效（`AddInApiFramework` 是否已處理，待確認）；Swagger 和測試台在所有環境都開放；CORS 允許任何私有 IP 搭配 credentials；沒有速率限制；DataProtection 金鑰以明文存在 DB |
| H4 | `Application/Services/TrhSFTP/*.cs` | 所有 `SftpClient` 都沒有驗證主機金鑰（host key） |
| H5 | `Controllers/FileView/FileViewController.cs:60-165` | 任何登入者都能瀏覽和刪除 log 根目錄（含退票文件）；是否需要限制角色，屬需求判斷 |

---

## 審查過、沒發現問題的部分
- SQL 全部參數化，沒有 SQL injection；`RepositoryBase` 的連線都有正確釋放；`SqlCaptureScope` 沒有洩漏。
- AES-GCM／RSA-OAEP 的用法符合台鐵規格，IV 每次隨機產生；extTransactionNo 的格式與碰撞機率都沒問題。
- Orders、Video、ReportCompare 沒有發現實際 bug。

## DB 確認紀錄（2026-11-26，本機 Centctrl）
- B15：成立，一旦超過就整批建單失敗，正式區需要查 sequence 目前值。
- F7：前提成立，本機未重現，維持潛在風險。
