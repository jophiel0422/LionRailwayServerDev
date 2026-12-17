# CENTCTRLAPI 程式審查報告（2026-11-27，Claude Fable 5.2，盲審）

## 0. 審查過程紀錄

| 項目 | 內容 |
|---|---|
| 審查對象 | `server_repo/LionTech.InAPI.CENTCTRLAPI`（.NET 10、Dapper、SQL Server） |
| 分支／commit | `testing`／`6cf3ff925c7d61122e79b1c1d369d001a62597d9`（工作目錄乾淨） |
| 模型 | Claude Fable 5.2（`claude-fable-5-2`），主審與 subagent 皆同 |
| subagent | 4 個，平行執行：①報表模組 ②檔案／SFTP／監控／測試端點／靜態頁（安全面）③需求單／訂單／商品／TRH001～105 直通 ④INSTO.Tap 架構摘要（Explore 型）。主審自己讀：啟動與 DI、驗證授權、交易層、台鐵 HTTP client、BookingJob、InApi 建單／確認、退票／換票、取消需求單、逾時票排程 |
| subagent 結果的處理 | 嚴重度「重大／高」的項目，主審都回到程式碼抽查過才列入；「中／低」多數沿用 subagent 的閱讀結果，表中以「(S)」標示來源為 subagent、主審未再逐行複核 |
| 查 DB | 有。本機 `Centctrl`：查 sequence、PK／唯一索引（含 filter）、欄位型別與長度，另跑數個「只回筆數」的彙總查詢。未讀 `db/dump/`。查完已 `/db down` |
| 耗時 | 約 15 分鐘（08:45 開始；subagent 各 3～8 分鐘平行） |
| 盲審遵守情形 | 寫完本文件前，未讀取或搜尋 `docs/CODE_REVIEW_20261126.md`、`docs/OPTIMIZATION_BACKLOG.md`、`docs/HOTFIX_20261126.md`，也未讀 README.md。repo 內 `docs/`、`.github/` 未讀、未引用。台鐵規格只參考工作區的 `docs/trh_spec/TRH_API_MOCK_REF.md` |
| 行號 | 皆相對於 `server_repo/LionTech.InAPI.CENTCTRLAPI/` |

### 過程中的失誤（如實記錄）

1. **遮罩失效一次**：列出 `appsettings.json` 結構時，遮罩只處理設定值，沒處理行尾註解；第 80、83 行的註解含疑似正式環境 SFTP 主機與密碼，因此出現在主審的工具輸出中。本文件不引用該值。兩個 subagent 也各自回報工具輸出中出現過寫死的帳密原文（未轉載）。
2. **用了一次 `cd`**（違反 CLAUDE.md 的操作規則），只做唯讀的 `find`／`wc`，之後改回絕對路徑。
3. **未涵蓋範圍**：`AesHelper`（台鐵電文加解密）、`ETicketPdfRenderService` 版面、各 TRH Input／Output model、Video 相關 service、測試專案內容（僅確認有 5 個測試檔、約 37 個測試）。這些區域沒有結論，不代表沒有問題。

### 信心標示

- **已確認**：讀過完整程式路徑，或在本機 DB 實測。
- **推測**：程式機制已讀過，但是否發生取決於註明的前提（台鐵行為、部署網路、資料分布）。
- 所有匿名端點的實際曝險都取決於網路層（ingress／防火牆）能否擋住，這點本次無法確認；表中不再逐項重複。

---

## 1. 問題清單（依嚴重度）

### 1.1 重大（C）：可直接造成金錢損失、資料外洩或兩邊帳不一致

| 編號 | 檔案:行號 | 問題 | 具體失敗情境 | 信心 |
|---|---|---|---|---|
| C-01 | `Common/Auth/TrhAllowAnonymousConvention.cs:52-66`；`Controllers/TRH00x/*` | 控制器名稱以 `TRH` 開頭就整個免驗證。TRH001～009、TRH101～105 直通端點沒有任何呼叫者檢查，也沒有環境開關 | 不登入 `POST /api/TRH001` 劃位、`/api/TRH002` 確認購票（扣旅行社作業金）、`/api/TRH005` 退票、`/api/TRH007` 換票、`/api/TRH101` 改商品 | 已確認 |
| C-02 | `appsettings.json:66`；`Controllers/InApi/Actions/InApiController.CreateTktOrder.cs:14-20`、`…ConfirmTktOrder.cs:14-20` | `InApi` 整個控制器列在匿名清單；`IExternalCallerAuthPolicy.Ensure` 只有 GetETicket 呼叫，建單與確認購票完全沒有檢查 | 不登入 `POST /api/InApi/CreateTktOrder` 再 `ConfirmTktOrder`，即以公司名義買票。需求單號格式 `REQ-yyyyMMdd-NNNNN` 可枚舉，也能確認別人建立、狀態為 1 的單 | 已確認 |
| C-03 | `Application/Services/WatchDog/WatchDogService.cs:876-888`；`Controllers/WatchDog/WatchServiceStatusController.cs:86-107` | `Path.Combine(root, "WatchDog", filename)` 不驗證 `filename`，端點 `[AllowAnonymous]` | `GET /api/Watch/ReadLogFileName?filename=<絕對路徑或 ../..>` 讀出主機上任意檔案，包含 `appsettings.json`（SFTP 密碼、webhook、連線字串密文）與含個資的 log | 已確認 |
| C-04 | `Controllers/TrhSFTP/TrhSFTPConsoleController.cs:33-155`；`Application/Services/TrhSFTP/TrhSFTPConsoleService.cs:26-33,86-91,532-551` | SFTP 檔案總管全部 action 匿名（屬性＋TRH 前綴雙重命中）；SIT 與 PROD 的主機、帳號、密碼寫死在原始碼當 fallback；遠端路徑接受 `/` 開頭絕對路徑 | 不登入 `POST /api/TrhSFTPConsole/DeleteDirectory`（`environmentCode=PROD`、`recursive` 預設 true）刪台鐵正式 SFTP 目錄；或下載對帳報表、覆蓋上傳檔 | 已確認（PROD 是否連得上取決於網路白名單） |
| C-05 | `Controllers/Schedule/ScheduleController.cs:9`；`Controllers/Schedule/Actions/ScheduleController.ExecuteJob.cs:10-28`；`Infrastructure/Auth/JobAuthPolicy.cs:38-43` | 排程觸發端點匿名，且權限檢查只在 `source=Manual` 時執行，自報 `source=Edi` 即放行；另提供 GET | `GET /api/Schedule/ExecuteJob?jobType=Booking&source=Edi` 可任意觸發訂票、送審等 job。配合 C-09 會提高重複購票機率 | 已確認 |
| C-06 | `Controllers/WatchDog/WatchServiceStatusController.cs:140-179`；`Application/Services/WatchDog/WatchDogService.TransactionErrorLog.cs:49-190` | TransactionErrorLog 的 List／Replay／Resolve／ReplayFallbackFiles 全匿名。Replay 把記錄內的 SQL 原樣重跑，無身分、無次數限制 | 以遞增 id 迴圈呼叫 Replay 重複寫入訂單／退票資料；呼叫 Resolve 把待處理錯誤全標成已忽略，`ResolvedBy` 可偽造 | 已確認 |
| C-07 | `appsettings.json:66`；`Controllers/Tickets/Actions/GetETicketController.cs:13-19`；`Application/Services/Tickets/GetETicket/GetETicketService.cs:52-101` | `Tickets.GetETicket` 在匿名清單，服務內不檢查呼叫者；單號可枚舉 | `GET /api/Tickets/GetETicket?reqOrdrNo=REQ-<日期>-00001…` 逐號下載含 QR Code 的有效電子車票 | 已確認 |
| C-08 | `Application/Services/Schedule/Jobs/BookingJob.cs:1230,1253-1303`；`Infrastructure/Persistence/TransactionExecutor.cs:51,73`；`Application/Services/Schedule/SchedulerRunner.cs:48`；`Infrastructure/DependencyInjection.cs:83-87` | TRH002（確認購票）不受回合 token 控制，可重試最長 1800 秒；但確認成功後的 DB 交易用的是 3 分鐘回合 token。`BeginAsync` 在 `try` 之外，token 已取消時連 TransactionErrorLog 都不會寫 | 台鐵變慢或命中 WAF，TRH002 重試到回合逾時後才成功 → 開連線即丟 `OperationCanceledException` → 票已出、作業金已扣，但 Ticket 仍是草稿（23）、需求單被標成 4（失敗），沒有任何錯誤記錄可供重放 | 已確認（觸發前提：單次 TRH002 含重試超過回合剩餘時間） |
| C-09 | `BookingJob.cs:32,103,109`；`Infrastructure/Repositories/Request/RequestRepository.cs:194-197,243-246,275-278` | 需求單鎖 5 分鐘就被回收（status 1→0），但單一 TRH002 可重試 30 分鐘；job 允許併發；`MarkResultAsync` 不比對 `lockedBy` | 第一個 run 卡在 TRH002 重試超過 5 分鐘 → 另一個 run 回收並重新撿同一張單 → 已確認旅客集合只認狀態 5／8／99，草稿不算 → 對同一批旅客重新劃位並確認 → **重複購票**。DB 的 `UX_Ticket_passenger`（已查，過濾掉 23／24）只會讓第二筆「落庫」失敗，擋不住第二次扣款 | 已確認（同 C-08 的觸發前提） |
| C-10 | `Infrastructure/DependencyInjection.cs:179-204`；`BookingJob.cs:1235-1241`；`Application/Services/Schedule/Jobs/UpdateOverTimeTicketJob.cs:68-78` | 所有 TRH POST（含劃位、確認、退票、換票）在逾時或 5xx 時由 HTTP 層原封重送。規格載明 `extTransactionNo` 重複會回 S10120；程式把 S10120 當一般失敗。全系統沒有「以 TRH008 查回真實狀態」的對帳，逾時票排程只處理狀態 24 | 第一次送出其實成功、回應超過 5 秒遺失 → 重送得到 S10120 → 本機記為失敗：TRH002 是「已扣款但本機無票」，TRH005 是「已退票但本機仍顯示有效票」 | 重送機制已確認；台鐵實際回覆依規格文件，屬推測 |

### 1.2 高（H）

| 編號 | 檔案:行號 | 問題 | 具體失敗情境 | 信心 |
|---|---|---|---|---|
| H-01 | `WatchDogService.cs:599-609`；`Application/Services/SerpVerification/SerpSingleSignOn.cs:45` | 匿名的 RefreshDog 在每小時 0～9 分用寫死的員編與 sessionId 走正式登入流程，該流程會對當前請求 `SignInAsync` | 每小時前 10 分鐘匿名 `GET /api/Watch/RefreshDog`，回應帶登入 cookie，之後可呼叫所有需登入 API | 程式路徑已確認；SERP 是否仍接受該 session 屬推測 |
| H-02 | `Controllers/Test/TRHSftpTestController.cs:70-83,141,159` | 測試用上傳端點匿名、無環境開關、`remotePath` 由呼叫者指定，用的是設定檔的 SFTP 帳密 | 匿名上傳任意檔到台鐵 SFTP 任意目錄（單次上限 100MB） | 已確認 |
| H-03 | `Controllers/Report/ReportController.cs:164,182,203,234,252` | 五支報表排程端點 `[AllowAnonymous]`，日期範圍無上限 | 匿名 `GET /api/Report/ImportTrhDailyReport?startDate=…&endDate=…` 刪除該區間未核准日報；`ExportTrhReport` 月中就把未滿月的月報上傳台鐵；`QueryAvailableBalance` 回傳作業金餘額 | 已確認 |
| H-04 | `Application/Services/Report/ReportService.cs:1591-1614`；`Controllers/Common/Actions/CommonController.GetFileController.cs:15-17,40-45` | 週報 CSV 的產生與下載兩端都匿名、檔名可預測；同一支 GetFile 的 `RefundDoc` 類別也匿名 | 匿名取得訂購單號、團號、員編、金額；退票佐證文件（可能含身心障礙證明）只要猜到檔名即可下載 | 已確認（RefundDoc 檔名可猜程度未驗證） |
| H-05 | `appsettings.json:80-83,91,97`（含第 80、83 行註解）；`TrhSFTPConsoleService.cs:26-33`；`WatchDogService.cs:603`；`wwwroot/watchDog.html:511`；`wwwroot/trh-test.html:433-435`；`appsettings.json:39-55` | 機密與內部識別資料 commit 進 repo：SFTP 主機／帳號／明文密碼（SIT 與疑似 PROD）、Teams webhook URL、寫死的 SSO 員編與 sessionId、報表權限員編清單 | 任何能讀 repo 的人取得台鐵 SFTP 存取權；搭配 C-03 則不需 repo 也拿得到 | 已確認 |
| H-06 | `Application/Services/Request/CancelRequestService.cs:58-59,80,107`；`RequestRepository.cs:170-176,243-246,275-278` | 取消需求單是「讀 status＝2 → 整列 UPDATE」，中間無鎖、UPDATE 不帶 `AND status=2`；job 的 `MarkResultAsync` 也無條件覆寫 | 預約單到期瞬間使用者按取消，job 同時撿單：畫面顯示已取消，票仍被訂出並扣款，之後狀態又被 job 蓋成 3／4／7 | 已確認 |
| H-07 | `BookingJob.cs:884-890,289-299,319-337` | Stage2 以 `Task.WhenAll` 平行確認，任一批次丟例外，其他批次「已確認成功」的結果整個遺失，`gotCnt` 不更新 | 同組 8 批中 1 批在落庫時出錯（如 C-09 的唯一索引衝突）→ 其餘 7 批票已出且已落庫，但需求單 `gotCnt` 偏低，被判成 4（全無）或 7（部分） | 已確認 |
| H-08 | `Application/Services/InApi/ConfirmTktOrder/ConfirmTktOrderService.cs:41,50,104-105,180-187`；`Infrastructure/Repositories/InApi/ConfirmTktOrder/ConfirmTktOrderRepository.cs:39-41,61-67` | (a) TRH002 成功後才寫 DB，失敗無補償；(b) 只檢查 `status==1`，而 1 同時是 BookingJob「處理中」的狀態，撈票條件是該單所有狀態 23 的票；(c) `QuerySingleOrDefault` 遇多筆 Order 丟例外；(d) 第 50 行在空清單時 NRE | (a) 票已出但本機仍是 23，重試被台鐵拒絕，永遠對不上；(b) job 處理中的單若只有一筆 Order，可被 ConfirmTktOrder 直接確認掉草稿（含比大小落選、待取消的座位） | (a)(c)(d) 已確認；(b) 程式路徑已確認，實際發生需時序配合 |
| H-09 | `Application/Services/Tickets/ConfirmRefundTicket/ConfirmRefundTicketService.cs:58-87,102-110,103` | 逐張呼叫 TRH005 再寫 DB，無交易；狀態檢查寫在迴圈內；`seatDetail` 為 null 時 NRE；`int.Parse` 未檢核 | 去回程兩張票：第一張台鐵已退、DB 已改，第二張狀態不符丟例外 → 只退一半。或台鐵已退但 DB 更新失敗 → 本機仍是有效票，電子車票仍可下載 | 已確認 |
| H-10 | `Application/Services/Tickets/ConfirmChangeTicket/ConfirmChangeTicketService.cs:59-82` | TRH007 成功後「舊票 UPDATE」與「新票 INSERT」不在同一交易；回應缺座位明細時第 81 行 NRE（此時 DB 已寫入空白新票） | INSERT 失敗 → 舊票已標換票、新票不存在，旅客在本機沒有有效票，但台鐵已換 | 已確認 |
| H-11 | `Application/Services/TRH002/TRH002Service.cs:65-92,115-128`；`RequestRepository.cs:170-176`；`Infrastructure/Repositories/Request/TrainRepository.cs:80-91`；`TicketRepository.cs:212-232` | TRH002 直通：用只填 `reqOrdrNo`、`status` 的新實體整列 UPDATE，非 null 預設值全寫入；Ticket 以 `extOrderNo` 更新卻在每個座位迴圈內執行 | 該需求單 `holidayId=''`、`creatorIp=''`、`tktCnt=0`、`needReturn=0`；同一 extOrderNo 多張票的票號／QR 全被最後一張覆蓋。本機 DB 有 2 筆 `holidayId=''` 的需求單，與此吻合 | 已確認（DB 佐證為本機快照） |
| H-12 | `Application/Services/TRH001/TRH001Service.cs:62-66,83-87,112,122-163` (S) | TRH001 直通：本機存的 `extOrderNo`／`customerId` 與送台鐵的不同；每張票各建一筆 Request／Order／Train 並重複寫入全部座位 | `tktCnt=3` 產生 3 張需求單、9 筆 Ticket；之後用台鐵認得的 extOrderNo 做 TRH002／003 查不到本機單，更新 0 筆且不報錯 | 已確認 (S) |
| H-13 | `Application/Services/TRH003/TRH003Service.cs`、`TRH005/TRH005Service.cs:19-96`、`TRH007/TRH007Service.cs` | TRH003／005／007 直通成功後完全不回寫 DB | 經直通端點取消／退票／換票後，本機票仍顯示有效，報表與已訂張數失準 | 已確認（TRH005 主審已讀；003／007 為 (S)） |
| H-14 | `Application/Services/TRH101/TRH101Service.cs:72-75,196-199`；`Application/Services/Product/ProductService.cs:286-289` | 送台鐵前把日期去掉分隔符，寫 DB 時卻拿原字串用 `yyyyMMddHHmmss` 解析 → 失敗得 null | 使用者對既有草稿送審或編輯：台鐵收到正確日期，本機四個日期全 NULL，之後無法開需求單。本機 DB 有 2 筆已送審但 `departDateS` 為 NULL 的商品，與此吻合 | 已確認 |
| H-15 | `TRH101Service.cs:110-146,184-212`；`Infrastructure/Repositories/TRH101/TRH101Repository.cs:56-61,160-197` (S) | 編輯失敗（含逾時）把 `holidayId` 清成 NULL，下一輪被當新商品重送；編輯成功卻卡在草稿狀態；直通新增不回寫 rowId，之後被 job 重複送審 | 台鐵出現重複商品；既有需求單指向舊 holidayId 成為孤兒 | 已確認 (S) |
| H-16 | `Infrastructure/Repositories/Report/ReportRepository.cs:1472-1486`；`ReportService.cs:339,952` | 日報重跑：刪除區間 `< endDate`，寫入區間 `<= endDate`，寫入又靠 NOT EXISTS 跳過 | `startDate=endDate` 的單日重跑什麼都不會變，卻回「成功」；每次重跑的迄日都不會被刷新 | SQL 與迴圈已確認；傳入刪除的實際日期參數為 (S) |
| H-17 | `ReportService.cs:486-751` (S) | 「先刪後寫」不在交易內；例外只回字串、HTTP 仍 200；第 746 行無條件把結果覆寫為「成功」 | 匯入中途失敗：6 天視窗資料已刪、台鐵資料只寫回一部分、內部資料完全沒產生，呼叫端卻看到成功 | 已確認 (S)；「台鐵檔出現空白日期」為推測 |
| H-18 | `Application/Services/Report/ExportReport/ExportReportService.cs:252`；`ReportRepository.cs:918-919` | 匯出月結 Excel 時重算並覆寫 `ReportMonthBording`，傳入的迄日少一天（`AddDays(-1)` 對上 `< @endDate`） | 匯出 12 月月結後，12/31 的乘車資料從月表消失；之後上傳台鐵的季報讀這張表，數字短少 | 已確認 |
| H-19 | `ReportRepository.cs:1010-1012,1064-1076,912-913,1415-1428` | 季／月交易報表三個缺陷：(a) 換票原票的票價重複加總；(b) `totalActualRefundAmount`、`totalAccruedTktPrice` 寫死 0 卻直接輸出到季報 CSV；(c) 季表的餘額 UPDATE 寫到 `ReportMonthTrans`（複製貼上錯表） | 上傳台鐵的季報金額錯誤；季首月的月表餘額被改成季末值 | (b)(c) 已確認；(a) 重複相加已確認，金額差異取決於欄位語意 |
| H-20 | `ReportService.cs:1266-1284`；`ConfirmRefundTicketService.cs:105-107` (S) | 人工退票批次：多附件以 `;` 串成一個檔名當單一檔開啟；CSV 欄位不跳脫；上傳失敗仍寫入紀錄 | 有兩個附件的退票申請使當日其後所有附件都不上傳；備註含逗號使送台鐵的 CSV 欄位錯位 | 已確認 (S) |
| H-21 | `BookingJob.cs:307-311,871-921`；`UpdateOverTimeTicketJob.cs:34-51`；`Infrastructure/Repositories/UpdateOverTimeTicket/UpdateOverTimeTicketRepository.cs:105-124` | 餘額不足（S99509）可立即重試，但確認失敗的劃位不取消，每輪重新劃一批；草稿票無人清理。逾時票排程每次撈「全部」狀態 23 的票逐筆打 TRH008，不看 token、沒有上限 | 餘額不足期間每輪多佔一批座位達 30 分鐘；狀態 23 的殘留列越積越多（本機 DB 已有 19 筆超過一天），排程耗時隨之成長 | 已確認（每輪間隔取決於外部排程頻率） |
| H-22 | `Infrastructure/Auth/DbPrincipalValidator.cs:42`；`Application/Services/SerpVerification/SerpSingleSignOn.cs:34-42`；`Application/Services/FileView/FileViewService.cs:136-188`；`Application/Services/Orders/OrdersService.cs:25-26`；`ProductService.cs:254-340,506-580` | 只有驗證沒有授權：登入不寫入任何角色；cookie 有效性檢查恆為 true（離職帳號無法撤銷）；查詢與刪改不檢查資料歸屬 | 任一登入者可查他組訂單明細（含 QR、票號）、刪除已上架商品、用 FileView 遞迴刪除整個 log／上傳目錄 | 已確認（FileView、Orders、Product 細節為 (S)；「全公司互查」是否為既定規則需確認） |

### 1.3 中（M）

| 編號 | 檔案:行號 | 問題與失敗情境 | 信心 |
|---|---|---|---|
| M-01 | `Application/Services/Tickets/UploadRefundDoc/UploadRefundDocService.cs:13-35`；`Application/Services/UploadfileService.cs:118-151` | 退票證明檔名取自上傳檔名片段，未過濾路徑字元 → 登入者可把檔案寫到上傳目錄外 | Windows 已確認、Linux 推測 (S) |
| M-02 | `UploadfileService.cs:87-173`；`CommonController.GetFileController.cs:59-64` | 上傳無副檔名白名單、沿用原檔名可覆蓋他人檔；`.svg` 以 inline 回傳且下載端匿名 → 同源儲存型 XSS | 已確認 (S) |
| M-03 | `TrhSFTPService.cs:154,277,349,399,463,511,547` 等 | SFTP 連線未驗證主機金鑰且用密碼驗證 → 中間人可取得密碼並竄改報表 | 已確認 (S) |
| M-04 | `appsettings.json:70-71,76-77`；`Infrastructure/Auth/ExternalCallerAuthPolicy.cs:43-52` | IP／員編白名單預設空陣列＝不限制，員編為自報值；全專案沒有 ForwardedHeaders 設定，反向代理後看到的可能都是代理 IP | 空白名單已確認；IP 一節推測 |
| M-05 | `Program.cs:188-224`；`appsettings.json:23` | Swagger、測試頁、測試控制器在所有環境開啟，`AllowedHosts` 為 `*` | 已確認 |
| M-06 | `Application/Services/Request/CreateRequestService.cs:64-66,131-165,243-297`；`DTOs/Request/CreateRequest/CreateRequestRequest.cs:58-59,120-141` (S) | 建需求單：`applicantNo` 可由 body 偽造；`tktCnt` 無範圍（可負數）；車次超過 4 碼被參數長度靜默截斷而訂到別班；未檢查回程日與起迄站 | 已確認 (S)；截斷後果推測 |
| M-07 | `CreateRequestService.cs:180-203` (S) | 建單不檢查商品狀態，未核准商品也能開需求單 | 已確認 (S) |
| M-08 | `Application/Services/InApi/CreateTktOrder/CreateTktOrderService.cs:32,83-229` | `.Result` 同步阻塞；多批次時後批失敗不取消前批劃位；TRH001 之後的 Order／Train／Ticket 寫入無交易，中途失敗需求單永遠停在狀態 1（本機 DB 有 1 筆符合） | 已確認 |
| M-09 | `TRH101Repository.cs:25-87`；`ProductService.cs:180-350` (S) | 名稱帶 `InTransaction` 的方法實際沒有交易 → 商品說明刪除後重寫失敗即遺失 | 已確認 (S) |
| M-10 | `Infrastructure/Repositories/Request/QueryBookingTimeAndBookedCount/QueryBookingTimeAndBookedCountRepository.cs:33-39` (S) | 已訂張數用 `COUNT(DISTINCT passengerSeq)`，但旅客序是「每張需求單內」的序號 → 多張單訂同車次時低估 | 已確認 (S) |
| M-11 | `Application/Services/TRH103/TRH103Service.cs:77-98`；`Infrastructure/Repositories/TRH103/TRH103Repository.cs:128-129` (S) | 影音編輯失敗時新增重複列；`DateTime?` 以字串長度 14 傳入（DB 欄位實為 `datetime`，已查） | 前者已確認、後者推測 (S) |
| M-12 | `CancelRequestService.cs:66`；`Application/Services/Request/QueryRequestDetails/QueryRequestDetailsService.cs:83-141` | `applicantTeamId` 為 NULL 時取消丟 NRE（DB 該欄可為 NULL，已查）；TRH001 直通建的單查明細必定 500 | 已確認（後者 (S)） |
| M-13 | `Application/Services/Schedule/Jobs/QuerySellingStaSyncJob.cs:40-44` (S) | 可販售車站同步 job 只查不寫，卻回報成功 | 已確認 (S) |
| M-14 | `Infrastructure/Throttling/ITrhApiThrottle.cs:25-42`；`BookingJob.cs:35-45,1394` | 限流器宣告了 token bucket 但 `AcquireAsync` 只用併發號誌；程式註解寫「20 連線／每秒 20 次」，實際是併發 8、無每秒上限 | 已確認 |
| M-15 | `TransactionExecutor.cs:51-63,73-84,123` | 交易層：開連線在 `try` 外；Commit 失敗時 catch 內再 Rollback 會丟新例外蓋掉原例外；寫錯誤記錄沿用可能已取消的 token | 已確認 |
| M-16 | `Infrastructure/HttpClients/Core/ApiClientHelper.cs:72,90,140,218`；`TransactionExecutor.cs:98-105`；`Infrastructure/HttpClients/SerpVerification/Client/SerpVerificationAPI.cs:41` | 台鐵電文明文（含票號、QR）、交易失敗的完整 SQL 參數、SSO sessionId 都寫進 log／DB；這些位置正是 C-03、C-06 可讀的地方 | 已確認（SerpVerificationAPI 為 (S)） |
| M-17 | `RequestRepository.cs:97`；`Infrastructure/Repositories/Request/OrderRepository.cs:35` | 單號取 `CAST(NEXT VALUE … AS VARCHAR(5))`；sequence 為 bigint、不循環、不按日重置（已查，目前約 800～900）。超過 99999 時 DB 實測丟錯誤 8115，之後無法建單 | 已確認（DB 實測）；到達時間取決於單量 |
| M-18 | `Program.cs:27-83` | CORS 允許 localhost 與所有私網 IP 來源並帶 credentials | 已確認 |
| M-19 | `WatchDogService.cs:81-332,659-671,702-712` (S) | RefreshDog 匿名且副作用多（打台鐵、連 SFTP、寫檔、發 Teams），回應洩漏內部主機與帳號；SFTP 讀寫測試實際沒測到遠端 | 已確認 (S) |
| M-20 | `Controllers/Common/Actions/CommonController.SerpSingleSignOn.cs:16-22`；`Program.cs:147-156` | SSO 的 `systemId` 由呼叫端決定、`sessionId` 走 query string；cookie 初始 8 小時並可延展 | systemId 一節推測 |
| M-21 | 報表多處（`ReportService.cs:844-875,782-817,1224-1275,1542-1571,1075-1184`；`ReportRepository.cs:462-468,1531-1544`）(S) | 報表其他正確性問題：季別年份用今天而非資料日期；起日非 1 號產生錯鍵月資料；人工退票申請在視窗內每日重送；季結「人工退票金額」母體錯誤；同一指標日／月／季算法不一致；原票資訊配對錯誤；上季週報只涵蓋幾天；監控檢查在特定日期必定誤報 | 多數已確認 (S)，個別前提見 subagent 註記 |
| M-22 | 報表各表（DB 已查） | 所有 `Report*` 表只有流水號 PK，沒有任何唯一索引；寫入靠「先查不存在再 INSERT」且無交易 → 同一報表同時跑兩次可產生重複列（本機 DB 目前 0 筆重複） | 無防護已確認；實際重複需併發觸發 |
| M-23 | `BookingJob.cs:1163-1167,1224,1273-1276` | 以陣列索引把台鐵回傳座位對應到旅客；座位數多於送出數會 IndexOutOfRange，少於則靜默少票但仍按原張數計入 | 推測（前提：台鐵回傳數量與 `tktCnt` 不符） |
| M-24 | `Application/Services/Schedule/Jobs/ProductReviewSubmitJob.cs:59-101` (S) | 送審 job 不冪等：台鐵成功但回寫失敗時下一輪重送 | 推測 (S) |

### 1.4 低（L）

| 編號 | 檔案:行號 | 問題 | 信心 |
|---|---|---|---|
| L-01 | `ConfirmTktOrderService.cs:96`；`CreateTktOrderService.cs:90`；`ConfirmRefundTicketService.cs:136`；`BookingJob.cs:54` | `sellingWindow` 寫死 `"Test"`／`"test"`／`"LinoTravel"`（疑似拼錯） | 已確認 |
| L-02 | `ApiClientHelper.cs:215` | 解密後對整段 JSON 做 `"true"`→`true` 字串取代，會改到內容剛好是 "true" 的字串欄位 | 已確認 |
| L-03 | `ApiClientHelper.cs:316-352` | 送出前用反射把 `extTxTime` 減 10 秒（註解稱暫時解法），與 log 記錄的 request 不一致 | 已確認 |
| L-04 | `Program.cs:118,121`、`85-86,178` | Teams notifier 與 `AddInfrastructure` 重複註冊；無參數的 `AddInfrastructure()` 是空殼 | 已確認 |
| L-05 | `Program.cs:230-235` | 例外處理 middleware 在驗證之前；Swagger、靜態檔在驗證之前（靜態管理頁匿名可下載） | 已確認 |
| L-06 | `SchedulerRunner.cs:39`；`Infrastructure/Repositories/Schedule/ScheduledJobStateRepository.cs:28-31,49-51` | `isEnabled` 只在不可併發的 job 檢查，無法用它停用 BookingJob；釋放鎖不比對持有者 | 已確認 |
| L-07 | `ConfirmRefundTicketService.cs:48-49`；`ConfirmChangeTicketService.cs:47-48` | 退／換票資格只看去程票；只持有回程票時必定被拒 | 已確認 |
| L-08 | `ConfirmTktOrderRepository.cs:187-195,266-267` | 更新 `gotCnt` 與 Train 不帶 direction／trnNo 條件（目前 InApi 僅單程所以未出事） | 已確認 |
| L-09 | `.vs/`（10 個檔案被 git 追蹤） | IDE 索引檔進版控，`.gitignore` 未排除 | 已確認 (S) |
| L-10 | 多處（`TRH002Service.cs:80,92`、`CancelRequestService.cs:93,107`、`TicketRepository.cs:170-210`） | UPDATE 不檢查影響筆數 | 已確認 |
| L-11 | `DTOs/Report/ReportRequest.cs:71-104`；`ReportService.cs:1479` (S) | 報表請求預設年份寫死 2027；月份字串直接 `int.Parse` | 已確認 (S) |
| L-12 | `Controllers/TrhSFTP/*`、`Controllers/FileView/*`、`UploadfileService.cs:172` (S) | 多個 controller 自行 catch 後把 `ex.Message` 回給呼叫端，繞過全域遮蔽 | 已確認 (S) |
| L-13 | `wwwroot/reportCompare.html:319-381` (S) | 報表欄位值未跳脫就寫入 innerHTML | sink 已確認，可利用性推測 |
| L-14 | 全專案 | 時間基準混用 `DateTime.Now`、`UtcNow.AddHours(8)`、SQL `GETDATE()` | 主機時區非 UTC+8 時才出事，推測 |

### 1.5 檢查後未發現問題

- **SQL 注入**：審查範圍內全部參數化；動態 SQL 只拼固定片段。
- `FileViewService` 的根目錄限制、`GetFile` 的純檔名檢查有效（問題在授權，不在路徑）。
- 無 `Process.Start`、無不安全反序列化、無開放重導；對外 URL 皆來自設定。
- `UX_Order_reqOrdrNo_combo`、`UX_RequestLeg_dir`、`UX_TrhProduct_holidayId`（filter `IS NOT NULL`）在 DB 中存在且與程式假設一致。
- DTO 的 `ordrProd` 最長 4、`ordrProdComp` 最長 30 與 DB 欄位長度一致（subagent 懷疑兩者對調，查 DB 後**不成立**；只是 `RequestRepository.cs:150` 的參數長度 50 比欄位寬）。

---

## 2. 建議馬上修（影響大、改動小）

依優先順序。每項都是幾行到幾十行的改動，不需要動架構。

1. **收掉匿名入口**（C-01～C-07、H-01～H-04）
   - `TrhAllowAnonymousConvention`：拿掉「TRH 前綴」與「Test」兩條自動規則，改成明確清單。
   - `appsettings.json` 的 `Auth:AnonymousControllers` 移除 `InApi`、`Tickets.GetETicket`、`Schedule`；系統對系統的呼叫改用共用金鑰或 mTLS，至少先把 `ExternalCallerAuthPolicy` 套到每個 InApi action 並填入白名單。
   - WatchDog、TrhSFTPConsole、Report 排程端點、`GetFile` 拿掉 `[AllowAnonymous]`；若排程器無法帶 cookie，改驗固定金鑰 header。
   - 測試控制器、SFTP console、Swagger 以 `IsDevelopment()` 包起來。
2. **`ReadLogFileName`／`DownloadLogFileName` 加 `Path.GetFileName` 與根目錄檢查**（C-03）。
3. **輪替並移出機密**（H-05）：SFTP 密碼（含註解與原始碼寫死的）、webhook URL、寫死的 SSO session。這些值已在 git 歷史中，必須視為已外洩。
4. **`JobAuthPolicy` 不再信任自報的 `source`**，並移除 GET 版本（C-05）。
5. **BookingJob 確認後落庫改用 `CancellationToken.None`**，並把 `BeginAsync` 移進 `try`（C-08、M-15）。原則：外部扣款成功之後的本機寫入不可被取消。
6. **把需求單鎖逾時（5 分鐘）調到大於 TRH002 總重試時間，或把 TRH002 的 1800 秒／200 次降到小於鎖逾時**；`MarkResultAsync`、`ReclaimTimedOutAsync` 加上 `lockedBy` 比對（C-09）。
7. **非冪等電文關閉 HTTP 層自動重送**（TRH001／002／005／007／101／103），或至少把 S10120 視為「結果未知」而非失敗（C-10）。
8. **`CancelRequest` 的 UPDATE 加 `AND status = 2` 並檢查影響筆數**（H-06）。
9. **TRH101 寫 DB 的日期改用去分隔符後的字串解析**（H-14），一行修正。
10. **`ExportReportService.cs:252` 拿掉 `AddDays(-1)`**（H-18）；`ReportRepository.cs:1422` 的表名改為 `ReportQuarterTrans`（H-19c）。
11. **TRH002 直通改成只更新 `status`／`finishAt`**（H-11），或直接停用直通端點（見第 1 點）。

---

## 3. 架構評估

### 3.1 分層與 DI

**現況**：`Controllers → Application/Services → Infrastructure/{Repositories, HttpClients}`，另有 `Domain/Entities`、`DTOs`。Repository 以 Scrutor 依命名掃描註冊；台鐵 15 支 API 各有 typed HttpClient；交易由 `ITransactionExecutor` 提供。

**優點**

- 資料夾與命名一致，找檔案容易；介面集中在 `Application/Interfaces`。
- `RepositoryBase` 把「可選的外部連線／交易」做成一致簽章，SQL 全參數化。
- `TransactionExecutor` + `SqlCaptureScope` 會在交易失敗時把 SQL 與參數存下來供重放，設計用心。
- 全域例外 middleware 統一錯誤格式與代碼；`TrhResponseHelper.EnsureSuccess` 統一台鐵回應判讀。
- 台鐵 client 有逾時、重試、WAF 偵測、呼叫紀錄（`ApiCallLog`）。

**問題**

- **分層是形式上的**。Service 直接組 SQL 實體、直接依賴 `Infrastructure.HttpClients.*` 的 model 型別；`Domain/Entities` 是純資料袋，沒有任何領域規則。「需求單狀態機」（0/1/2/3/4/5/6/7）散在 BookingJob、InApi、TRH001/002 直通、CancelRequest、逾時票排程五處，各寫各的數字常數，而且彼此衝突（狀態 1 同時代表「job 處理中」與「InApi 待確認」，見 H-08）。
- **同一件事有三套實作**。「劃位→確認→落庫」在 BookingJob、InApi、TRH001/002 直通各寫一次，行為不同（extOrderNo 的產生方式、落庫欄位、失敗處理都不一樣）。本次找到的資料一致性問題大多出在較少人維護的那兩套。
- **交易邊界靠自覺**。有 `ITransactionExecutor`，但報表模組完全沒用、Product／TRH101 名稱寫 `InTransaction` 實際沒有、退票與換票在外部呼叫後逐句 autocommit。
- **DI 有殘留**：重複註冊、空殼方法、`Program.cs` 內用完整命名空間手寫註冊，與 `AddApplication`／`AddInfrastructure` 並存。
- **大檔案**：`ReportRepository.cs` 1756 行、`ReportService.cs` 1699 行、`BookingJob.cs` 1424 行（其中近半是歷次修改的敘事註解）。註解記錄了決策脈絡，但也顯示邏輯是一層層疊上去的，沒有回頭收斂。

### 3.2 外部 API 呼叫與一致性模型

這是整個系統最弱的地方，也是本次重大問題的來源。

- 系統實際在做的是「**跨兩個系統的交易**」（台鐵扣款 + 本機落庫），但程式把它當成「呼叫 API 然後寫 DB」。沒有 outbox、沒有「意圖先落庫」、沒有對帳。
- 目前的流程是：呼叫台鐵 → 成功才寫 DB。任何在兩者之間的失敗（逾時、取消、DB 錯誤、行程重啟）都會留下「台鐵有、本機沒有」的狀態，且**沒有任何機制會發現它**。逾時票排程只處理取消狀態（24），不處理「其實已確認」。
- 重試策略與冪等性不匹配：對非冪等的電文做傳輸層重送，卻沒有把「重複交易序號」當成需要查證的訊號。
- 逾時設定互相矛盾：單次 5 秒、TRH002 總時限 30 分鐘、job 回合 3 分鐘、鎖回收 5 分鐘。四個數字沒有一起設計。

**建議的目標模型**（見 4.1）：先把「要做的事」寫進 DB（含預先產生的 `extTransactionNo`），再呼叫台鐵，再標記完成；另有一支對帳 job 以 TRH008 處理所有停在中間狀態的列。

### 3.3 驗證與授權

- 預設需登入是對的，但例外是用「控制器名稱前綴」與設定檔字串決定的，結果是新增一個名稱以 TRH 開頭的控制器就自動變匿名（SFTP console 就是這樣中的）。
- 系統對系統的呼叫（InApi、排程器）沒有真正的身分機制，只有自報的員編與預設為空的白名單。
- 使用者端只有「登入與否」，沒有角色、沒有資料歸屬檢查。

### 3.4 可維護性與新增 API 的成本

新增一支一般的查詢 API 需要動 **6～8 個檔案**：

1. `DTOs/<模組>/<功能>/XxxRequest.cs`、`XxxResponse.cs`（常另有 `XxxDataModel.cs`）
2. `Application/Interfaces/Services/.../IXxxService.cs`
3. `Application/Services/.../XxxService.cs`
4. `Application/Interfaces/Repositories/.../IXxxRepository.cs`
5. `Infrastructure/Repositories/.../XxxRepository.cs`
6. `Controllers/<模組>/Actions/<模組>Controller.Xxx.cs`（partial）
7. 主 partial controller 的建構子加欄位與參數（`TicketsController` 已有 10 個依賴）

Repository 靠 Scrutor 自動註冊；Service 的註冊在 `AddApplication`（未逐行讀，推定也是掃描）。若是新的台鐵電文，還要加 `HttpClients/TRHxxx/{Client,Input,Output}`、介面，以及在 `DependencyInjection.cs` 手動加一段 `AddTrhHttpClient`。

成本主要來自：每個功能一組獨立的介面（幾乎都只有一個實作、也沒有對應測試在用）、partial controller 把所有 action 的依賴集中到同一個建構子。

測試：5 個測試檔、約 37 個測試，集中在 BookingJob 的純函式（打包、旅客序）與日期工具。**沒有任何測試涵蓋「台鐵成功但 DB 失敗」這類路徑**，也沒有 repository 的整合測試。

### 3.5 與 INSTO.Tap/api（PHP Slim，已停用）對照

| 面向 | CENTCTRLAPI（.NET） | INSTO.Tap（PHP Slim） | 評語 |
|---|---|---|---|
| 分層 | Controller／Service／Repository／HttpClient，介面齊全 | Action → Core（含 SQL）→ DB 三層，無介面、無 model 類別 | .NET 版形式完整但偏重；PHP 版扁平好懂但邏輯與 SQL 混在一起 |
| 新增一支 API | 6～8 個檔 | 2 個檔（Action class + route 一行） | PHP 版成本低很多 |
| 驗證 | 預設需登入，但靠名稱前綴與 `[AllowAnonymous]` 開洞，系統對系統呼叫幾乎無驗證 | 基底類別 `AppBase::__invoke` 強制每支 API 走 HMAC 簽章 + 時間窗 + IP 白名單 | **PHP 版明顯較好**：驗證寫在基底的 template method，新 API 不可能漏掉。.NET 版漏了十幾個端點 |
| 輸入檢核 | DataAnnotations，分散在各 DTO，很多欄位沒寫範圍 | 每支 Action 宣告一個 `$check` 陣列，白名單過濾多餘欄位 | PHP 版較一致；.NET 版工具更強但用得不完整 |
| 錯誤處理 | 全域 middleware + `ApiException` + 錯誤碼列舉，HTTP 狀態碼正確 | HTTP 永遠 200 + 業務碼；DB 錯誤直接 `die()` | **.NET 版較好** |
| 資料存取 | Dapper，全參數化，有交易執行器（但沒全面使用） | 自寫 PDO 包裝，多處字串插值，主流程無交易 | **.NET 版較好** |
| 外部呼叫 | typed client + 逾時 + 重試 + 呼叫紀錄 | 裸 curl，無逾時、無重試、無 log，部分關閉 SSL 驗證 | **.NET 版較好**，但重試套在非冪等操作上反而製造了新問題 |
| DI | 建構子注入 | 把整個 container 當 service locator，到處 `new` | **.NET 版較好** |
| 機密 | 明文寫在 `appsettings.json` 與原始碼並 commit | 設定檔不進 git，部署走 Secret Manager（但 Slack token 寫死在原始碼） | PHP 版流程較好 |
| 測試 | 少量單元測試 | 無 | 都不足 |
| 兩邊共通的弱點 | 「外部成功、本機寫入失敗」沒有補償或對帳；webhook／直通路徑繞過主流程另寫一套 | 同左（金流 3D 回呼繞過 framework 另寫 raw SQL） | 兩個專案在同一個地方跌倒 |

**值得從 PHP 版借的兩個做法**：

1. 驗證放在所有端點都必經的基底／管線，不讓個別端點選擇退出。
2. 新增 API 的儀式要少。.NET 版可以用 minimal API 或「一個功能一個檔案」（request、handler、SQL 放一起）達到類似效果，不需要每個功能四個介面。

---

## 4. 優化建議（依效益排序）

### 4.1 把「台鐵交易」收斂成單一元件，並採用「意圖先落庫 + 對帳」

- 建一個 `TrhTransaction` 表（或沿用 `ApiCallLog` 加狀態欄）：呼叫前先寫入一列 `Pending`，內含預先產生的 `extTransactionNo`、`extOrderNo`、操作種類、關聯單號。
- 呼叫台鐵後更新為 `Succeeded`／`Failed`／`Unknown`（逾時、S10120、落庫失敗都算 Unknown）。
- 一支對帳 job 定期掃 `Pending`／`Unknown`，用 TRH008 查回真實狀態並補寫本機資料。
- BookingJob、InApi、退票、換票都改呼叫這個元件；TRH001～007 直通端點改為只在開發環境存在。

這一項解決 C-08、C-09、C-10、H-08～H-13 的根因。

### 4.2 需求單狀態機集中

- 狀態改用列舉，轉換規則寫在一處（例如 `RequestStateMachine.TryTransition(from, to)`），所有 UPDATE 都帶 `WHERE status = @expected` 並檢查影響筆數。
- 把「job 處理中」與「InApi 待確認」拆成不同狀態。
- 鎖的取得、續租、釋放都比對 `lockedBy`；長流程定期續租，取代固定 5 分鐘回收。

### 4.3 驗證與授權重整

- 匿名改為「明確標註 + 啟動時列印清單」，並加一個測試：列舉所有端點，匿名者必須在白名單內，否則測試失敗。
- 系統對系統呼叫用共用金鑰 header 或 mTLS，另設一個 authentication scheme，不要與使用者 cookie 混用。
- 加入角色／資料歸屬（至少：報表、商品管理、檔案管理、退換票）。

### 4.4 報表模組

- 每次產生報表包在單一交易內（刪除 + 寫入）；日期區間統一用半開區間 `[start, end)`。
- 各報表表格補上唯一索引（如 `(dataSource, extSrcId, boardingDate)`），改用 upsert。
- 「匯出」不應有寫入副作用；重算與匯出分成兩支。
- 同一指標只寫一次公式（SQL view 或共用函式），日／月／季都引用它。
- 檔案內容用 CSV 函式庫輸出，不要手工串字串。

### 4.5 設定與機密

- 機密移到環境變數或機密管理服務；`appsettings.json` 只留非機密預設值。
- 逾時、重試、鎖回收、回合預算放在同一個設定區段，並在啟動時檢查不變式（例如「鎖回收 > 單筆最長處理時間」）。

### 4.6 降低新增 API 的成本

- 只有一個實作且沒有測試替身的介面可以拿掉，或至少不再新增。
- partial controller 改為每個 action 用 `[FromServices]` 取自己的依賴，主檔不再累積建構子參數。
- 提供一個新增 API 的樣板（request + handler + SQL + 測試）。

### 4.7 測試

優先補這三類，都不需要連台鐵：

1. 以假的 TRH client 模擬「成功後 DB 失敗」「逾時後重送得到重複序號」「回合逾時」，驗證不會重複購票、不會遺失已購票。
2. 端點授權清單測試（見 4.3）。
3. 報表以固定資料集驗證日／月／季加總一致。
