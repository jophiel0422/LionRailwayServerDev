# CENTCTRLAPI 架構替換規劃（Strangler Fig）

- 建立日期：2026-11-28
- 盤點依據：`server_repo` `testing` 分支 commit `6cf3ff9`、本機 DB `Centctrl`
- 策略修訂：2026-12-03 新架構改放獨立專案 `Centctrl.Api`；拿掉切換開關，改為發版切換，唯讀舊端點暫留 `/api/Deprecated/...`（第 1、4、5、6、7 節）
- 策略修訂：2026-12-12 新版改放 `/api/v2/`，舊版（含會改變資料的端點）留在原路徑並帶停用標頭，呼叫端在 2027-01-31 前改接（第 1、4、5、6、7 節）
- 複核更新：2026-12-03 依 `testing` 分支 `bf36f18` 複核並更新本文件（端點 109 → 130、Redis 限流與監控、新資料表、新待確認事項），核對結果見 [RECHECK_20261203.md](RECHECK_20261203.md)
- 複核更新：2026-12-11 依 `testing` 分支 `bb88dc3` 更新驗證方式（改為 Basic＋Cookie、移除匿名名稱規則與設定清單）、端點（130 → 105）、台鐵電文直通與 SFTP 主控台的移除（第 2、3、4、8 節與附錄 A）
- 相關文件：[archive/CODE_REVIEW_20261126.md](archive/CODE_REVIEW_20261126.md)（問題清單）、[OPTIMIZATION_BACKLOG.md](OPTIMIZATION_BACKLOG.md)（優化建議，新架構的設計依據）
- 狀態：規劃中，尚未開始

## 1. 做法

不一次重寫，也不另開服務。新架構寫在新專案 `Centctrl.Api`，由現有主程式參考，一起編譯、一起部署；新增的 API 一律寫在 `Centctrl.Api`，舊功能一組一組取代。最終目標是完全拋棄舊程式。

- 同一個程序：共用部署、登入 Cookie、DB。不另開服務，避免兩邊同時跑排程（例如兩個 BookingJob 同時訂票）。
- `Centctrl.Api` 不參考舊專案，編譯上就無法呼叫舊程式。並存期間必須共用的狀態（台鐵限流額度等）由主程式轉接，見 [NEW_ARCHITECTURE.md](NEW_ARCHITECTURE.md)。
- 新版在 `/api/v2/`，舊版原路徑不變。前端與其他部門的系統依 v2 規格改接，在停用期限（Sunset，2027-01-31）前完成。
- 不設切換開關，以路徑區分版本：取代某支 API 的那次發版，新版上線在 `/api/v2/...`，舊版留在原路徑並帶停用標頭；背景 job 直接換成新的（第 5 節）。呼叫端改接後發現問題可暫時改回舊版路徑；新版本身出問題時重新部署上一版。
- 全部取代完後，把主程式的組裝移進 `Centctrl.Api`，刪除舊專案（第 5 節「收尾」）。
- 新架構的設計見 NEW_ARCHITECTURE.md，各項優化的來由見 OPTIMIZATION_BACKLOG。

---

## 2. 現況盤點

### 2.1 HTTP 端點（共 105 個）

「呼叫者」是依驗證方式與命名推定，標「待確認」的要和前端、維運確認（見第 8 節）。端點數以 `[Http*]` attribute 計；`6cf3ff9` 時為 109 個，`bf36f18` 為 130 個。`bb88dc3` 移除台鐵電文直通 14 個（`TRH001`～`TRH009`、`TRH101`～`TRH105` 的直通端點）、台鐵 SFTP 主控台 8 個、`api/test/sftp/upload`、錯誤重放 2 個（`TransactionErrorLog/{id}/Replay`、`ReplayFallbackFiles`）、商品 `UploadProductImages`，新增 `api/test/whoami`，共 105 個。

驗證方式由 controller／action 上的 attribute 決定（`bb88dc3` 起，`TrhAllowAnonymousConvention` 名稱規則與設定檔 `Auth:AnonymousControllers` 已移除），下表「目前驗證」的寫法：

- Basic＋Cookie：`[Authorize]`，預設政策要求公司框架的 Basic（網址參數 `ClientSysID`）與 SSO 登入 cookie 都通過（`RequireAllAuthenticationSchemesRequirement`）。
- Basic：`[Authorize(Policy = "ExternalSystemCaller")]`，只要求 Basic，不需要登入 cookie。
- 免驗證：`[AllowAnonymous]`。

另有全域 `AuthorizeFilter`（`MvcOptions.Filters`）。Basic 的處理程式在本機是 `IgnorePermissionHandler`，不檢查 `ClientSysID`；正式區用哪一種從開發機無法確認。`api/Watch/*`、`api/test/*` 與四個監控頁（`watchDog.html`、`transactionErrorLog.html`、`trhThrottleStatus.html`、`trh-test.html`）另經 `MonitoringAccessGuardMiddleware`：IP 白名單（`Monitoring:IpWhitelist`）與共用帳密（`Monitoring:BasicAuthUsername`／`BasicAuthPassword`），兩者各自有設定時才生效，`api/Watch/RefreshDog` 例外。

| 類別 | 路由 | 端點數 | 呼叫者（推定） | 目前驗證 |
|---|---|---|---|---|
| 需求單 | `api/Request/*` | 5 | 前端 | Basic＋Cookie |
| 票務（退票、換票、餘座、電子票） | `api/Tickets/*` | 9 | 前端；`GetETicket` 另供外部 | Basic＋Cookie；`GetETicket` 為 Basic，業務層另以 `IExternalCallerAuthPolicy` 檢查 IP 與呼叫者員編白名單（設定 `ExternalApi`） |
| 訂單查詢 | `api/Orders/*` | 2 | 前端 | Basic＋Cookie |
| 報表查詢與匯出 | `api/Report/Query*`、`ExportReport`、`ExportDailyReportCsv` | 11 | 前端 | Basic＋Cookie |
| 商品 | `api/Product/*` | 11 | 前端 | Basic＋Cookie |
| 影片 | `api/Video/*` | 4 | 前端／內部頁（`TmpAdd`、`TmpQuery` 待確認） | Basic＋Cookie |
| 共用（代碼表、站名、檔案、SSO） | `api/Common/*` | 5 | 前端 | Basic＋Cookie；`GetFile`、SSO（含登出）免驗證 |
| 對外系統建單 | `api/InApi/*` | 7 | 外部系統（待確認是哪些） | Basic |
| 排程觸發 | `api/Schedule/ExecuteJob`（GET／POST） | 2 | 外部排程器（EDI）、人工 | Basic；人工觸發另經 `JobAuthPolicy` |
| 報表 EDI | `api/Report/ImportTrhDailyReport`、`ExportTrhReport`、`CheckReport`、`ExportInternalWeeklyCsvEDI`、`QueryAvailableBalance` | 5 | 外部排程器 | Basic |
| 車站同步 EDI | `api/TRH105/GetStationSyncJob` | 1 | 外部排程器 | Basic |
| 內部工具：檔案瀏覽 | `api/FileView/*` | 6 | 內部人員（`fileView.html`） | Basic＋Cookie |
| 內部工具：報表比對 | `api/ReportCompare/*` | 5 | 內部人員（`reportCompare.html`） | Basic＋Cookie |
| 內部工具：監控、錯誤處理、限流監控 | `api/Watch/*` | 12 | 內部人員（`watchDog.html`、`transactionErrorLog.html`、`trhThrottleStatus.html`）；`RefreshDog` 由排程呼叫 | Basic＋Cookie，另經 `MonitoringAccessGuardMiddleware`；`RefreshDog` 為 Basic |
| 內部工具：例外 log 檢視 | `api/ExceptionLogViewer/*` | 5 | 內部人員（`exceptionLogView.html`） | Basic＋Cookie |
| 測試 | `api/Test`（含 `api/test/page`、`api/test/whoami`）、`api/test/mock/*`、`api/test/teams/*` | 15 | 開發；`trh-test.html` 依賴 `api/test/mock/*` | Basic＋Cookie，另經 `MonitoringAccessGuardMiddleware`；`api/test/teams/send-sample` 會實際發 Teams 訊息。測試控制器隨正式版部署，沒有環境判斷 |
| 其他 | `api/health`、Swagger | — | 監控、開發 | `api/health` 免驗證；Swagger 只在非正式環境掛載 |

另外，`Program.cs:372-375` 把 wwwroot 再掛到 `/api` 底下，位置在登入檢查之前，管理頁與測試頁都能經 `/api/*.html` 不登入取得。其中四個監控頁受 `MonitoringAccessGuardMiddleware` 管制（見上）；`reportCompare.html`、`exceptionLogView.html`、`fileView.html`、`video.html`、`queryVideo.html` 不受管制，頁面本身取得不需登入，頁面呼叫的 API 要 Basic＋Cookie。這不是端點，未計入上表。

完整端點清單見附錄 A。

### 2.2 背景處理

觸發方式有四種：

1. 外部排程器（EDI）呼叫 `api/Schedule/ExecuteJob?jobType=…&source=Edi`。
2. 人工觸發：`source=Manual`，經 `JobAuthPolicy` 檢查。
3. 事件觸發：`CreateRequestService` 建單後寫入 `IJobTriggerQueue`，由 `JobTriggerConsumerHostedService`（BackgroundService）立即執行 Booking。
4. 常駐週期：`TrhThrottleMonitorHostedService`（BackgroundService，`Program.cs:93` 註冊）每分鐘自行醒來，直接呼叫 `TrhThrottleAlertJob.RunAsync`，並寫一筆監控快照到 `TrhThrottleMetricsHistory`、清除 30 天前的資料。

目前有兩個 BackgroundService（3、4）。第 4 種不經 `SchedulerRunner`、不寫 `JobRunLog`，DB 的排程停用開關對它無效；多 Pod 時以 Redis `SET NX` 鎖選一個 Pod 執行，鎖 TTL 50 秒短於 60 秒週期、不釋放也不比對持有者（N-14）。Redis 未設定時各 Pod 全部執行，取鎖發生例外時該輪跳過。同一個 job 也能經 `ExecuteJob` 觸發，兩條路徑不共用互斥。

1～3 的執行框架是 `SchedulerRunner`，狀態與紀錄寫在 `ScheduledJobState`、`JobRunLog`。每一輪時限 3 分鐘。

| Job | 用途 | 可併發 | 台鐵電文 | 主要資料表 | 其他相依 |
|---|---|---|---|---|---|
| `Booking` | 依需求單向台鐵訂位、確認 | 是 | TRH001、002、003 | Request、RequestLeg、RequestTicketNeed、Order、Train、Ticket | 事件觸發 |
| `UpdateOverTimeTicket` | 處理逾時未確認的票 | 是 | TRH008 | Request、Order、Train、Ticket、ApiCallLog | — |
| `ProductReviewSubmit` | 商品送審 | 否 | TRH101 | TrhProduct、TrhProductDesc、FilesLog | SFTP 上傳圖片 |
| `ProductReviewStatusSync` | 同步審核狀態 | 否 | TRH102、104 | TrhProduct、Video | — |
| `ProductImageUpload` | 商品圖片上傳 | 否 | — | — | 待確認內容 |
| `QuerySellingStaSync` | 同步可販售車站 | 否 | TRH105 | TraStaid | Teams 通知 |
| `TestEDI_Visible` | 測試用 | 是 | — | ApiCallLog | — |
| `TrhThrottleAlert` | 台鐵限流監控告警 | 否 | — | —（歷史表由 hosted service 寫，不是 job 本身） | Redis 計數、Teams 告警；平常由 `TrhThrottleMonitorHostedService` 每分鐘執行，也可經 `ExecuteJob` 觸發。歸 Phase 0 限流閘門 |

`Booking` 的台鐵電文不變，但限流改由 HTTP pipeline 的 `TrhThrottleHandler` 處理；TRH001 回 S00451 時整單改為待重試（status 6），沒有次數或時間上限（N-07）。

外部排程器的排程表（哪個 job 多久跑一次）不在 repo 內，見第 8 節。

### 2.3 台鐵電文使用者

| 電文 | 用途 | 使用者 |
|---|---|---|
| TRH001 | 訂位 | BookingJob、CreateTktOrderService |
| TRH002 | 確認訂票（付款） | BookingJob、ConfirmTktOrderService |
| TRH003 | 取消訂位 | BookingJob |
| TRH004／005 | 退票試算／確認 | CalculateRefundTicketService、ConfirmRefundTicketService |
| TRH006／007 | 換票試算／確認 | CalculateChangeTicketService、ConfirmChangeTicketService |
| TRH008 | 查詢訂單 | UpdateOverTimeTicketJob |
| TRH009 | 查餘座 | AvailableSeatService |
| TRH101～104 | 商品、影片送審與查詢 | 商品／影片 Service、相關 Job、TRH101～104Service |
| TRH105 | 可販售車站 | QuerySellingStaSyncJob、TRH105Service |

`bb88dc3` 移除了台鐵電文直通端點與 `TRH001`～`TRH009` 的 `TRHxxxService`；`TRH101`～`TRH105` 的 Service 仍在，由商品、影片、車站同步使用。

### 2.4 台鐵 SFTP

| 遠端目錄 | 方向 | 用途 | 使用者 |
|---|---|---|---|
| `/req` | 上傳 | 月報、季報檔 | `ReportService.ExportTrhReport` |
| `/req` | 上傳 | 人工退票申請與附件 | `ReportService.ExportTrhReportManualRefund` |
| `/req` | 上傳、下載、刪除 | 連線健康檢查（測試檔） | `WatchDogService` |
| `/res/rpt` | 下載 | 台鐵日報（`TRH_DAILY_PERF*`、`TRH_DAILY_TRANS*`，含 DETAIL） | `ReportService.ImportTrhDailyReport` |
| `/res/rpt` | 下載 | 人工退票結果 | `ExportTrhReportManualRefund`、`ReportRefundService` |
| 設定 `TRHSftp:RemotePath` | 上傳、刪除 | 商品圖片 | `ProductService`、`ProductReviewSubmitJob` |

連線資訊在 appsettings。原本寫死後備值的 `TrhSFTPConsoleService.cs`（SFTP 主控台）已在 `bb88dc3` 移除。

### 2.5 報表

| 流程 | 觸發 | 資料來源 → 寫入 | 輸出 |
|---|---|---|---|
| 匯入台鐵日報 | EDI `ImportTrhDailyReport` | SFTP `/res/rpt` 的 CSV → ReportDailyBording、ReportDailyTrans、ReportDetailDaily* | — |
| 產生月報、季報並上傳 | EDI `ExportTrhReport` | Train／Ticket → ReportMonth*、ReportQuarter* | `TRH_SALES_MONTHLY`、`TRH_TRANS_MONTHLY`、`TRH_SALES_QUARTERLY`、`TRH_TRANS_QUARTERLY`，上傳 `/req` |
| 人工退票 | `ExportTrhReportManualRefund` | → ReportManualRefund | 上傳 `/req`，結果從 `/res/rpt` 取回 |
| 報表檢查 | EDI `CheckReport` | 比對 SFTP 檔案與 DB | 回傳缺漏訊息 |
| 內部週報 CSV | EDI `ExportInternalWeeklyCsvEDI` | Ticket 等 | `TRH_WEEKLY_lionTravel_*.csv`（透過 `GetFile` 下載） |
| 剩餘作業金 | EDI `QueryAvailableBalance` | — | 數值 |
| 前端報表查詢 | `api/Report/Query*` | Report* 表 | JSON |
| 對帳報表匯出 | `ExportReport` | ReportDaily*、ReportMonth*，並會重算月／季彙總 | Excel |
| 日報 CSV 匯出 | `ExportDailyReportCsv` | ReportDaily* | CSV |
| 報表比對工具 | `api/ReportCompare/*` | 台鐵檔案與 DB 比對 | 內部頁 |

### 2.6 其他外部相依

| 相依 | 用途 | 使用者 |
|---|---|---|
| SERP | 單一登入驗證（`SerpVerification:BaseUrl`） | `SerpSingleSignOn` |
| Teams webhook | 錯誤與狀態通知 | WatchDogService、ReportService、TRH105Service、ExceptionFileLogService、TransactionExecutor、TrhThrottleAlertJob、TeamsNotificationTestController |
| Redis | 台鐵限流的每秒計數（固定時間窗，每秒 18 次）、全域併發號誌、限流監控計數、監控 hosted service 的 leader 鎖。連線設定在 `appsettings.json` 的 `Redis` 區段（含密碼，值不列）；`Redis:ENV` 預設 `test`，正式區需另設。Redis 未設定或故障時退回本機限流（每 Pod 每秒 9 次） | `ITrhApiThrottle`、`TrhThrottleHandler`、`ITrhThrottleMetrics`、`TrhThrottleMonitorHostedService`（註冊在 `Infrastructure/DependencyInjection.cs`） |
| 本機檔案目錄（`Logging:File:Path`） | log、上傳檔（退票文件、商品圖）、報表檔 | 多處，共 32 處引用 |
| DB `DataProtectionKeys` | 登入 Cookie 金鑰（多台共用） | `DbXmlRepository` |
| 套件 `LionTech.AspNetCore.InApi` | 框架、log 中介層 | `Program.cs` |

### 2.7 資料表

列數為本機 DB（測試資料），僅供判斷資料表是否在用。

| 表 | 本機列數 | 讀寫者 | 歸屬群組 |
|---|---|---|---|
| Request | 603 | RequestRepository、查詢類 Repository、GetETicket、UpdateOverTimeTicket、Report | G4 |
| RequestLeg | 746 | RequestLegRepository、查詢類 Repository | G4 |
| RequestTicketNeed | 1,226 | RequestTicketNeedRepository、ConfirmTktOrder、QueryRequestDetails | G4 |
| Order | 558 | OrderRepository、票務、查詢、Report、UpdateOverTimeTicket | G4（G3 讀寫） |
| Train | 594 | TrainRepository、票務、查詢、Report | G4（G3 讀寫） |
| Ticket | 4,032 | TicketRepository、票務、查詢、Report、UpdateOverTimeTicket | G4（G3 讀寫） |
| ReportDailyBording／Trans、ReportDetailDaily* | 100～3,659 | ReportRepository、ReportCheck、ReportCompare | G2 |
| ReportMonth*、ReportQuarter* | 2～3 | ReportRepository、ReportCheck | G2 |
| ReportManualRefund | 3 | ReportRefundRepository | G2 |
| TrhProduct、TrhProductDesc | 71、79 | ProductRepository、TRH101／102Repository | G5 |
| Video | 0 | TRH103／104Repository | G5 |
| TraStaid | 484 | TRH105Repository | G5 |
| train_fare | 92,906 | GetStations、GetAvailableStations（只讀） | G1 |
| opagm20 | 23,534 | OrdersRepository、QueryRequestList（只讀） | G1 |
| SystemCodes | 200 | GetCodeList、ConfirmChangeTicket、Report | 共用 |
| ScheduledJobState、JobRunLog | 10、0 | 排程框架 | 共用（Phase 0） |
| ApiCallLog、TransactionErrorLog、SftpLog、FilesLog | ApiCallLog 5，其餘 0 | 各自的 Repository；ApiCallLog 另由 `api/Watch/TrhThrottle/ApiCallStats` 讀取（最長 30 天彙總） | 共用（Phase 0） |
| TrhThrottleMetricsHistory | 本機補建 | 寫：`TrhThrottleMonitorHostedService`（每分鐘一筆、保留 30 天）；讀：`api/Watch/TrhThrottle/History` | 共用（Phase 0 限流） |
| DataProtectionKeys | 0 | DbXmlRepository | 共用 |

DB 內沒有 view、stored procedure、function、trigger；sequence 有 `seq_Request`、`seq_Order`。`train_fare`、`opagm20` 程式只讀不寫，資料來源待確認。

`TrhThrottleMetricsHistory` 在 repo 只有 entity 與 repository，沒有建表 SQL；本機的表由工作區 `db/patches/` 依 entity 補建。`recordedAt` 存 UTC，與其他表存本地時間不同。另外程式依賴索引 `IX_ApiCallLog_RequestAt`（查詢失敗時以 try/catch 降級），repo 沒有建立腳本、本機 DB 也沒有（見 Q10）。

日報明細查詢（`ReportRepository` 的 `QueryDailySettlementDetailAsync`）改為 JOIN Ticket／Order／Request／opagm20，G2 因此讀到 G4 的表；JOIN 只以 `extOrderNo`＋`traOrderNo` 對應，明細列數會倍增（N-06）。

---

## 3. 替換單位：依共用狀態分組

替換的單位不是單支 API，而是「共用同一份狀態的一組功能」。同組功能要一起換，否則新舊程式對同一份狀態的假設不同，一致性問題不會消失（例：新的取消用條件式更新，舊的 BookingJob 寫結果時不檢查狀態，競態仍在）。

| 群組 | 內容 | 共用狀態 | 外部相依 | 風險 |
|---|---|---|---|---|
| G1 唯讀查詢 | 代碼表、站名、可售站、訂單列表、需求單列表與明細、已訂張數 | 只讀 Request／Order／Ticket 等 | 無 | 低 |
| G2 報表 | 日報匯入、月季報產生上傳、人工退票、報表查詢與匯出、報表檢查、比對工具 | Report* 表；日報明細查詢另讀 Ticket／Order／Request | SFTP、Teams | 中（金額正確性） |
| G3 退票、換票 | 試算、確認、退票資訊、上傳退票文件、電子票 | 讀寫 Order／Train／Ticket | TRH004～007、TRH009 | 中高（金額、台鐵狀態一致） |
| G4 訂票核心 | 建需求單、取消、BookingJob、InApi 建單與確認、UpdateOverTimeTicket | Request、RequestLeg、RequestTicketNeed、Order、Train、Ticket 的狀態與鎖 | TRH001～003、TRH008 | 高（重複購票、金錢損失） |
| G5 商品、影片、車站同步 | 商品提案、圖片、送審與同步、影片、可販售車站 | TrhProduct*、Video、TraStaid | TRH101～105、SFTP | 中 |
| G6 內部工具 | FileView、WatchDog、交易錯誤紀錄、例外 log 檢視、限流監控頁（`api/Watch/TrhThrottle/*`）、測試頁、mock 整合測試（`api/test/mock/*`）、Teams 通知測試 | 無業務狀態（直接操作外部或檔案）；限流監控頁讀 Redis 計數、`TrhThrottleMetricsHistory`、ApiCallLog | SFTP、檔案系統、Redis、Teams | 安全風險中（端點都要 Basic＋Cookie，監控頁另有存取管制；`/api/*.html` 靜態頁仍不需登入），業務風險低 |

Redis 限流元件（`ITrhApiThrottle`、`TrhThrottleHandler`、監控計數）、`TrhThrottleAlert` job 與 `TrhThrottleMonitorHostedService` 不屬於任何群組，是舊程式的共用基礎設施；新程式的台鐵 client 經主程式轉接共用它的額度（第 4 節）。只有監控頁端點屬 G6。

G3 會讀寫 G4 的票與訂單。G3 先換時，只能改它自己的流程（試算、確認、寫入方式），不改 G4 擁有的狀態定義；狀態機統一在 G4 替換時定案。

---

## 4. Phase 0：新架構基礎

在取代任何舊功能前先建立。設計細節見 [NEW_ARCHITECTURE.md](NEW_ARCHITECTURE.md)。

「狀態」欄依 `feature/20261207_權限管理` 的 `7f9756c`（2026-12-17）。

「位置」欄：新程式＝寫在 `Centctrl.Api`，不改舊程式；主程式＝掛在主程式的全域設定，會影響舊端點；舊程式＝要改舊程式本身，屬舊程式的問題，整理成回報交給團隊（見 [RECHECK_20261203.md](RECHECK_20261203.md)）。

| 項目 | 內容 | 位置 | 對應 | 狀態 |
|---|---|---|---|---|
| 專案結構 | `Centctrl.Api`：`Features/<群組>/<功能>/` 放端點、輸入、handler；`Shared/` 放新程式的共用元件 | 新程式 | OPT-002 | 完成 |
| 預設要登入 | 新程式的處理流程對每支端點以登入 cookie 檢查登入，匿名只在個別 endpoint 標 `AllowAnonymous()`，並由架構測試比對白名單。不使用主程式的預設授權政策（見 NEW_ARCHITECTURE D8）。主程式的預設政策在 `bb88dc3` 改為 Basic 與登入 cookie 都要通過，前端網頁用的新端點只檢查登入 cookie、不要求 Basic；給其他部門呼叫的端點另成一組，驗證方式見 Q14（NEW_ARCHITECTURE D8，2026-12-11） | 新程式 | OPT-001 | 完成（`ApiPipeline`；架構測試比對匿名白名單） |
| 舊端點的匿名白名單 | `bb88dc3` 已移除名稱規則與設定清單，免驗證只剩方法上的 `[AllowAnonymous]`（`GetFile`、SSO），給其他系統呼叫的端點改為 `ExternalSystemCaller`。剩下的是 `Program.cs:372-375` 在登入檢查前把 wwwroot 掛到 `/api` 的靜態檔案（四個監控頁以外不受管制） | 主程式 | P0、L-05、N-05、N-11 | 未做（主程式；只寫新 API 期間不需要） |
| 呼叫端驗證 | 其他部門的系統呼叫新端點時，用 API key 或簽章，加上 IP 限制；正確處理 `X-Forwarded-For` | 新程式 | P0、H3 | 未做（第一支給其他部門呼叫的新端點才需要） |
| 授權宣告 | 以 policy 表達呼叫端類型；資源歸屬（本人或同組別）在 handler 中檢查 | 新程式 | OPT-001 | 完成（權限與部門範圍檢查）；呼叫端類型等呼叫端驗證 |
| 輸入檢核 | 檢核屬性加 `IValidatableObject`，進入 handler 前回 400 | 新程式 | OPT-004、V1 | 完成 |
| 錯誤對應 | 預期錯誤回 4xx，未預期才回 500 | 新程式 | OPT-005 | 完成 |
| 台鐵 client | `SendAsync<TIn, TOut>`，逾時、重試依電文設定。限流額度經主程式轉接，與舊程式共用同一份。新 client 自組 pipeline：限流等待在單次逾時之外（N-01）、會改變狀態的電文（TRH001／002／003／005／007）不自動重試（N-13）。舊 client 的缺陷（N-01～N-04、N-13）屬舊程式問題 | 新程式 | OPT-002、OPT-013、B4、B12 | 完成（`Shared/Trh/TrhClient`，第一支使用的是 SeatQuery） |
| 外部操作紀錄 | 呼叫會改變台鐵狀態的電文前先記錄意圖，結果不明時交給對帳處理；記錄在擴充後的 `ApiCallLog`（NEW_ARCHITECTURE D9「呼叫紀錄」） | 新程式 | OPT-014、B1～B4、B7～B10 | 紀錄完成（送出前寫 `ApiCallLog`、記錄狀態）；結果不明交給對帳的處理未做 |
| 時間 | 統一用 `TimeProvider` | 新程式 | 測試性 | 完成 |
| DB 變更 | 新程式需要的資料表、索引以版本化腳本納入 repo | 新程式 | OPT-007、OPT-003 | 完成（`Centctrl.Api/Database/`） |
| 測試基礎 | 黑箱情境測試框架（第 6 節）：本機 DB 快照還原、trh_mock 補上請求紀錄、同一組測試可對新舊實作跑 | 新程式 | 第 6 節 | 完成，做法與內容所寫不同：測試 DB `CentctrlTest` 每次重建；台鐵端用測試內的 `FakeTrh`，新舊版的呼叫都經過它；同一組測試對新舊實作跑 |
| 端點呼叫量紀錄 | 記錄每個端點的呼叫次數與呼叫來源，作為停用舊版的依據 | 主程式 | 第 5 節、Q3、Q4 | 未做（停用舊版前才需要） |
| 追蹤編號 | 一個請求從進入、觸發 job、送台鐵電文到寫呼叫紀錄，都帶同一個編號 | 新程式 | OPT-008 | 部分：`TraceIdentifier` 只寫進未預期錯誤的 log，未帶進 `ApiCallLog` 與 job |
| 重複送出防護 | 建單、確認等會產生狀態的請求，以請求帶的唯一鍵判斷是否已處理 | 新程式 | OPT-009 | 未做（第一支會改變狀態的 API 才需要） |
| 交易邊界 | handler 開交易的統一寫法；呼叫台鐵前先 commit，不在交易中等外部回應 | 新程式 | OPT-010 | 部分：有 `Db.InTransactionAsync`；呼叫台鐵前先 commit 的寫法等第一支會改變狀態的 API |
| 設定與機密 | 新程式的設定啟動時檢查，不合格不啟動；機密由部署環境注入，不放 appsettings | 新程式 | OPT-011 | 部分：DB、台鐵設定啟動時檢查；機密由部署環境注入未做 |
| job 執行權 | 新 job 同一份工作同時只有一個執行者，中斷後先向台鐵查證再接續。新程式自己管理排程，以 DB 租約與定時延長保證單一執行，前端系統管理頁可設定排程、查看執行紀錄（NEW_ARCHITECTURE D16，2026-12-17） | 新程式 | OPT-012、N-14 | 未做（設計已定，與第一個新 job 台鐵日報對帳一起做） |
| 台鐵日報對帳 | 每日以 `/res/rpt` 日報逐筆比對我們的訂單、退票，差異發通知。新舊實作都適用，取代前就先上線 | 新程式 | 第 6 節、B1～B10 | 未做。舊程式已有逐筆比對 `api/ReportCompare/*`（頁面 `reportCompare.html`）：報表表中 `dataSource` 為 `tra`（匯入的台鐵日報）與 `internal`（由 Ticket／Train／Order／Request 產生）兩份，以 `seatUUID`、票號、交易類型比對，要人工查詢才執行、不發通知；自動執行的 `CheckReportEDI`（WatchDog 也呼叫）只比筆數。新版沿用比對規則，補每日自動執行、差異通知、與 `ApiCallLog` 結果不明的紀錄連結 |

「主程式」位置的兩項會改變現有端點的行為，上線前要依第 8 節確認每個匿名端點的實際呼叫者。只寫新 API 的期間，不需要這兩項。

---

## 5. 替換順序

| 順序 | 群組 | 理由 |
|---|---|---|
| 0 | Phase 0 基礎 | 新 API 與取代舊功能都要用 |
| 1 | G6 內部工具 | 安全風險最高、業務邏輯最少；能停用的直接停用（測試頁、`bf36f18` 新增的 mock 整合測試與 Teams 通知測試控制器；台鐵電文直通與 SFTP 主控台已在 `bb88dc3` 移除），其餘搬到管理員權限後 |
| 2 | G1 唯讀查詢 | 風險最低，用來驗證新架構好不好用 |
| 3 | G2 報表 | 資料表獨立；順便修正 R1～R5 |
| 4 | G5 商品、影片、車站同步 | 獨立流程，與訂票無關 |
| 5 | G3 退票、換票（2026-12-28 完成前端用的 7 支） | 需要台鐵 client 和外部操作紀錄 |
| 6 | G4 訂票核心 | 規模最大、風險最高；狀態機、條件式更新、對帳 job 一次到位 |

### 5.1 每個群組的步驟

1. 盤點：列出該組所有端點、job、資料表欄位與實際行為（含目前的錯誤行為是否有人依賴）。
2. 補測試：對舊實作錄下行為，作為比對基準（第 6.1 節）。單支 API 的詳細順序見 NEW_ARCHITECTURE 第 4 節「取代一支舊 API 的順序」。
3. 實作：在 `Centctrl.Api` 以新架構實作，路徑在 `/api/v2/` 下。
4. 驗證：差異全部歸類、該組驗證方式（第 6.3 節）通過。
5. 發版：新版上線在 `/api/v2/...`，舊版依下表處理。前端改呼叫 v2 時，該 API 的前端 e2e 情境改由真 server 提供（第 5.3 節）。
6. 觀察：依第 6.4 節觀察；出問題時重新部署上一版。
7. 停用：舊版達到停用條件後，刪掉舊端點與只被它使用的舊 Service、Repository、介面、DI 註冊。

| 舊版類型 | 發版時 | 理由 |
|---|---|---|
| 唯讀端點（查詢、報表查詢） | 留在原路徑，程式不動，回應帶停用標頭（Deprecation、Sunset） | 呼叫端依自己的時程改接 v2；可做影子測試（第 6.3 節） |
| 會改變資料或呼叫台鐵的端點 | 同上 | 呼叫端同樣需要轉換時間。新版必須能與舊版寫同一份資料：新的 DB 約束、單號規則、狀態判斷不能讓舊版的寫入失敗，也要能處理舊版寫入的資料。不做影子測試，兩邊都打等於執行兩次 |
| 背景 job | 直接刪除，新 job 同一次發版加入；同時請維運移除外部排程器上對應的設定 | job 沒有 URL，新舊同時存在會處理同一批資料；新 job 由新程式自己排程（NEW_ARCHITECTURE D16） |

停用條件：已過 Sunset 期限（2027-01-31），且端點呼叫量紀錄顯示比對工具以外沒有呼叫。唯讀端點另需影子測試沒有非預期差異。

### 5.2 收尾

全部群組取代完後：

1. 不屬於任何群組的 `TrhThrottleAlert`、`TrhThrottleMonitorHostedService` 改寫成新 job（NEW_ARCHITECTURE D16），此時所有 job 都由新程式管理，外部排程器不再呼叫本服務。
2. 把主程式的組裝（目前的 `Program.cs`：認證、CORS、middleware、DI）移進 `Centctrl.Api`，由它成為主程式。
3. 刪除舊專案、主程式中的轉接類別與舊測試專案。
4. 黑箱測試全部重跑。黑箱測試只打 HTTP，不依賴內部類別，換主程式後同一組測試照跑。

---

### 5.3 前端開發環境與 mock_server

前端（Railway）開發時經 vite proxy 呼叫後端。改寫期間分流：

- `/api/v2/...` 轉到本專案的主程式（本機 6704）。
- 其他 `/api/...` 轉到 Railway 的 `mock_server`（本機 8082）。

設定方式（`project_railway/vite.config.ts` 的 `server.proxy`，`/api/v2` 要排在 `/api` 前面）：

```js
'/api/v2': { target: process.env.API_V2_TARGET || 'http://127.0.0.1:6704', changeOrigin: true },
'/api':    { target: API_TARGET, changeOrigin: true },
```

登入改用 `/api/v2/auth/login` 後，登入 cookie 由主程式發出，存在前端的網域下，送往兩邊的請求都會帶；mock_server 不檢查 cookie。

`mock_server` 是過渡期的工具：每支舊 API 改寫成 v2、前端改呼叫 v2 之後，它在 mock_server 的對應段落不再使用，可以刪除。全部改完時前端只接主程式，mock_server 停用。v2 的 API 不在 mock_server 另做一份，避免兩份規則不一致。

前端 e2e 依賴 mock_server 的固定情境（例如團號含 `WAITING`、`PENDING`、`NOSEAT` 時結果不同、建立後依經過時間改變狀態）。每支 API 改由主程式提供時，它的 e2e 情境依性質搬到：

| 情境 | 改由 |
|---|---|
| 台鐵訂位、退票、換票的結果（訂不到、部分完成、處理中） | `trh_mock` 依請求內容或設定回不同結果，主程式照實際流程產生狀態 |
| 列表需要固定資料（各種狀態的單） | e2e 專用的種子資料，跑 e2e 前灌進專用資料庫（比照後端測試的 `CentctrlTest`） |
| 依經過時間變化的狀態 | `trh_mock` 控制回應時機，或 e2e 中直接推進狀態 |

用主程式跑前端時，本機要開著 SQL Server、`serp_mock`、主程式；牽涉台鐵的 API 另需 `trh_mock`。

後端連線依開發者分兩種：

| 開發者 | `/api/v2` 轉到 | 其他 `/api` 轉到 |
|---|---|---|
| 開發後端的人（本機有主程式） | 本機主程式 `127.0.0.1:6704` | 本機 mock_server，或測試主機 |
| 只做前端的工程師 | 測試主機 | 測試主機 |

測試主機跑的是同一支主程式，舊 API 與 v2 都由它提供，所以只做前端的工程師兩條 proxy 規則都指向測試主機，不需要 mock_server 與本機後端。瀏覽器看到的一律是前端的 `localhost`，主程式的同源檢查（`Sec-Fetch-Site`）與登入 cookie 不受影響。

測試主機要滿足的條件：

- 部署含 v2 API 的版本。後端新增或修改的 API 部署後前端工程師才用得到，在那之前依 `ApiSpec/` 的規格做畫面。
- 測試主機的資料庫執行過 `Centctrl.Api/Database/` 的建表與 seed 腳本。
- 前端工程師的員編登錄在測試主機的 AppUser 並指派角色（由超級管理者用 UserSave 處理），否則登入後收到 S4031。登入走測試主機接的 SERP，需要能登入那個環境的帳號。
- 角色與使用者資料是共用的：測試新增、修改、刪除角色時用各自建立的測試角色，不改 seed 的「一般使用者」「超級管理者」「報表匯出」。

## 6. 驗證新版正確性

基準有兩個：前端用的端點以甲方 API 規格（`Railway/api/` 下最新的 `台鐵假期_API_*.xlsx`）為準；其他部門用的端點沒有可信規格（repo 內文件不採用），以舊版實際行為為準。先把舊版的行為錄下來，新版要重現，不同之處逐項說明。

### 6.1 錄下舊版行為

每組替換前，在本機以舊實作跑一組情境（本機 DB 載入 dump、trh_mock、serp_mock），每個情境記錄四類結果：

| 記錄項目 | 怎麼取得 |
|---|---|
| HTTP 狀態碼與回應內容 | 測試直接比對，JSON 逐字比對：欄位名稱大小寫、null 是否輸出、日期與數字格式都要一致 |
| DB 異動 | 情境前後對相關資料表做快照比對（排除時間戳、流水號等每次不同的欄位） |
| 送給台鐵的電文 | trh_mock 記錄收到的請求，依順序比對電文代碼與內容。目前 mock 只印一行摘要，需補上請求紀錄與查詢端點 |
| 產出檔案 | 報表 Excel、CSV、上傳 SFTP 的檔案逐列比對 |

測試寫成打 HTTP 的黑箱測試，不呼叫內部類別，同一組測試才能對新舊實作都跑。情境除了正常流程，至少包含：

- 輸入錯誤：缺欄位、票種重複、張數為負等。
- 台鐵回業務錯誤碼。
- 台鐵逾時、HTTP 500、WAF 拒絕。
- 重試後成功。
- 同一請求重複送出。

台鐵端的異常用 trh_mock 的 `scenarios.json` 切換，mock 已支援錯誤碼、WAF、HTTP 500、逾時、前 N 次失敗。情境以檔案切換，測試要循序執行。

### 6.2 差異歸類

新版跑同一組測試，每一項與舊版不同的結果只能歸入兩類之一：

- 預期的修正：舊版的 bug 或不當行為，或舊版與 API 規格不符之處，必須對應 CODE_REVIEW、OPTIMIZATION_BACKLOG 的編號或規格條目（例如 R1 的月底資料、OPT-005 的狀態碼），並寫成名稱以「差異_」開頭的測試，列出舊版與新版各自的結果；舊版刪除時一併刪除。
- 非預期差異：新版的 bug，修到一致為止。

有未歸類的差異就不發版。差異若會改變其他呼叫者看到的結果（例如 500 改成 400），發版前要通知對方。

### 6.3 依群組性質加做的驗證

| 群組 | 方式 | 原因 |
|---|---|---|
| G1 唯讀查詢 | 發版後的影子測試：比對工具以相同參數分別呼叫原路徑（舊版）與 `/api/v2/...`（新版），記錄差異 | 沒有副作用，可以用真實資料驗證 |
| G2 報表 | 發版前取過去數個月的資料，新舊各產生一次，逐列比對資料表與輸出檔；報表查詢端點發版後另做影子測試 | 結果可完整重算，歷史資料就是最好的測資 |
| G3 退票、換票，G4 訂票 | 不做影子測試，以 6.1 情境測試為主，發版前在台鐵 SIT 跑過一輪完整流程 | 會改變台鐵狀態，同時跑兩份會重複退訂票 |
| G5 商品、影片、車站同步 | 情境測試，加上在 SIT 實際送審一次 | 與台鐵審核流程互動 |
| G6 內部工具 | 情境測試與人工驗收 | 使用者少、無業務狀態 |

影子測試從外部呼叫兩個 URL 比對，新版程式內不呼叫舊版。

### 6.4 發版後

- 出問題時重新部署上一版。上一版的舊實作仍完整，可以直接退回。
- 台鐵日報對帳（Phase 0）：每日比對台鐵日報與我們的訂單、退票，這是業務層面最終的正確性檢查。
- 與發版前比較錯誤率、各錯誤碼件數、回應時間，以及報表數字。

### 6.5 限制

本機連不到台鐵 SIT，6.1、6.2 只能證明新版在 mock 下與舊版行為一致；mock 的回應格式也是依規格推測，尚未對照實際台鐵回應。G3、G4、G5 發版前一定要在能連 SIT 的環境驗證。

---

## 7. 規則

- `Centctrl.Api` 不參考舊專案。並存期間必須共用的狀態由主程式轉接，新程式只依賴自己定義的介面。
- 新程式不依賴主程式的全域行為（預設登入、檢核回應、例外處理），自己宣告，收尾移除舊主程式時行為不變。
- 背景 job 任何時候只由一邊處理：取代某群組時，該組的 job 在同一次發版換成新版，不讓新舊 job 同時撿同一批資料。
- 對外回應格式：前端用的端點依 API 規格；其他部門用的端點維持舊版實際輸出（欄位名稱大小寫、null 輸出、日期格式），不用框架預設值。格式若要調整，另案和對方協調，不混在替換裡。
- 舊版端點留在原路徑到停用期限為止，達到停用條件就刪（第 5.1 節）。並存期間兩份實作寫同一份資料，新版必須相容舊版的寫入（兩份單號規則造成 B15 就是並存出錯的例子）。
- 換之前一定先有測試；目前 repo 只有 6 個測試檔（另有放在正式程式內、以 HTTP 端點形式存在的 mock 整合測試），這是最大的前置工作。
- 修改舊功能時，優先順便換到新架構，避免進度停在一半。
- 每個群組替換都依 CLAUDE.md 規則開 `feature/*` 分支。

---

## 8. 待確認事項

| # | 問題 | 影響 | 問誰 |
|---|---|---|---|
| Q1 | InApi 的呼叫者是哪些外部系統？用什麼方式驗證最可行（API key、IP、簽章）？ | Phase 0 呼叫端驗證 | 對接系統窗口 |
| Q2 | 外部排程器（EDI）呼叫哪些端點、頻率、從哪個 IP？ | Phase 0 白名單、G2 | 維運 |
| Q3 | 前端用到的端點以甲方 API 規格 `FunctionList` 為準（`Railway/api/EXTRACT.md`）。`Video/TmpAdd`、`TmpQuery` 不在規格內（`api/TRH*` 直通端點已在 `bb88dc3` 移除），是否有其他部門的系統在用？ | G6 能否直接停用 | 開發、其他部門窗口 |
| Q4 | 內部工具頁（WatchDog、FileView、報表比對）誰在用？正式區是否需要？ | G6 | 維運、業務 |
| Q5 | 正式區 ingress 是否對外開放？ | P0 急迫程度 | 維運 |
| Q6 | `train_fare`、`opagm20` 的資料由誰、如何匯入？ | G1 | DBA／維運 |
| Q7 | `ProductImageUpload` job 實際做什麼？是否還在用？ | G5 | 開發 |
| Q8 | 台鐵是否有可用於對帳的查詢電文（例如以 extTransactionNo 查交易結果）？ | Phase 0 外部操作紀錄、G4 | 已確認（2026-12-01，依 `docs/trh_spec/`）：TRH008 以 `extOrderNo` 查詢訂單狀態與座位；`extTransactionNo` 僅用於重複檢核（S10120），不能用來查詢。呼叫前須先保存 `extOrderNo`，見 OPT-012 |
| Q9 | 正式區是否已有 Redis？連線位置、高可用、`Redis:ENV` 是否設為 `prod`？Pod 數是多少？ | Phase 0 限流閘門的降級額度（N-03）、設定與機密 | 維運 |
| Q10 | `IX_ApiCallLog_RequestAt`、`TrhThrottleMetricsHistory` 是否已建在正式區？由誰、用什麼腳本建立？ | Phase 0 DB 變更（遷移腳本 baseline 要涵蓋）、G6 監控頁 | 開發／DBA |
| Q11 | 正式區反向代理實際轉送哪些路徑？`/api/*.html` 是否可從外部取得？ | Phase 0 匿名白名單的急迫程度（`Program.cs:372-375` 靜態掛載） | 維運 |
| Q12 | `api/Watch/TrhThrottle/*` 監控端點、`api/test/mock/*` 與 `api/test/teams/*` 測試控制器（`bb88dc3` 起要 Basic＋Cookie，另經監控頁存取管制），正式區是否需要？ | G6 能否直接停用、Phase 0 匿名白名單 | 開發 |
| Q13 | 前端用到的 `api/Tickets/GetETicket`（`bb88dc3` 起為 `ExternalSystemCaller`：只要求 Basic 與業務層 IP／員編白名單，另供外部系統）與 `api/Common/GetFile`（`[AllowAnonymous]`，也用來下載 EDI 週報 CSV）都不需要登入，權限功能無法在後端檢查（`docs/PERMISSION_PLAN.md` 5.4）。舊的 `GetETicket` 除了前端還有其他單位在用。待定：GetFile 怎麼處理；舊 `GetETicket` 的外部呼叫者是誰、之後要不要改驗證方式 | G3 改寫 GetETicket、共用 GetFile；權限功能的後端檢查 | 開發、外部呼叫端窗口 |
| Q14 | 給其他部門呼叫的新端點要不要用框架的 Basic（`ClientSysID` 加 infra 平台登記）檢查呼叫端系統？前端網頁用的新端點不做（NEW_ARCHITECTURE D8，2026-12-11）。已查得：非 `Development` 環境會以 controller／action 名稱向 infra 平台檢查；Minimal API 可用框架的 `PermissionEndpointFilter`，擋下時直接回 401、沒有外框。待決定：用框架 Basic 還是自己的 API key；新 API 在 infra 平台的登記方式。細節見 NEW_ARCHITECTURE D8 | 給其他部門呼叫的新端點的驗證方式（與 Q1、NEW_ARCHITECTURE Q4 一起決定） | 開發、架構組 |

---

## 附錄 A：端點清單

依 `testing` 分支 `bb88dc3`。驗證欄：BC 為 `[Authorize]`（Basic 與登入 cookie 都要通過）；B 為 `[Authorize(Policy = "ExternalSystemCaller")]`（只要求 Basic）；A 為 `[AllowAnonymous]`（免驗證）。M 表示另經 `MonitoringAccessGuardMiddleware`（第 2.1 節）。

| 群組 | 方法 | 路徑 | 驗證 |
|---|---|---|---|
| G4 | POST | `api/Request/CreateRequest` | BC |
| G4 | POST | `api/Request/CancelRequest` | BC |
| G1 | POST | `api/Request/QueryRequestList` | BC |
| G1 | POST | `api/Request/QueryRequestDetails` | BC |
| G1 | POST | `api/Request/QueryBookingTimeAndBookedCount` | BC |
| G4 | POST | `api/InApi/CreateTktOrder` | B |
| G4 | POST | `api/InApi/ConfirmTktOrder` | B |
| G1 | POST | `api/InApi/QueryRemainingSeats` | B |
| G1 | POST | `api/InApi/GetStations` | B |
| G1 | GET | `api/InApi/GetAvailableStations` | B |
| G1 | POST | `api/InApi/GetTrainStationList` | B |
| G3 | GET | `api/InApi/GetETicket` | B |
| G3 | POST | `api/Tickets/CalculateRefundTicket` | BC |
| G3 | POST | `api/Tickets/ConfirmRefundTicket` | BC |
| G3 | POST | `api/Tickets/RefundTicketInfo` | BC |
| G3 | POST | `api/Tickets/UploadRefundDoc` | BC |
| G3 | POST | `api/Tickets/CalculateChangeTicket` | BC |
| G3 | POST | `api/Tickets/ConfirmChangeTicket` | BC |
| G1 | POST | `api/Tickets/QueryRemainSeats` | BC |
| G3 | GET | `api/Tickets/GetETicket` | B |
| G3 | GET | `api/Tickets/GetFile` | BC |
| G1 | POST | `api/Orders/QueryOrderList` | BC |
| G1 | POST | `api/Orders/QueryOrderDetails` | BC |
| G1 | POST | `api/Common/GetCodeList` | BC |
| G1 | POST | `api/Common/GetTrainStationList` | BC |
| 共用 | GET | `api/Common/GetFile` | A |
| 共用 | GET | `api/Common/SerpSingleSignOn` | A |
| 共用 | POST | `api/Common/SerpSingleSignOn/logout` | A |
| G2 | POST | `api/Report/QueryBoardingSalesStatList`、`QueryBoardingSalesStatDetail`、`QueryDailySettlementList`、`QueryDailySettlementDetail`、`QueryBoardingMonthlyList`、`QueryBoardingQuarterlyList`、`QueryMonthlySettlementList`、`QueryQuarterlySettlementList`、`QueryMonthlyRefundDetail`（9 個） | BC |
| G2 | POST | `api/Report/ExportReport` | BC |
| G2 | POST | `api/Report/ExportDailyReportCsv` | BC |
| G2 | GET | `api/Report/ImportTrhDailyReport` | B |
| G2 | GET | `api/Report/ExportTrhReport` | B |
| G2 | GET | `api/Report/CheckReport` | B |
| G2 | GET | `api/Report/ExportInternalWeeklyCsvEDI` | B |
| G2 | POST | `api/Report/QueryAvailableBalance` | B |
| G2 | GET／POST | `api/ReportCompare/Index`、`CompareDailyBording`、`CompareDailyTrans`、`CompareDetailDailyBording`、`CompareDetailDailyTrans` | BC |
| G5 | GET | `api/Product/GetHolidayList`、`GetImage`、`GetImageById/{id}`、`QueryProductList` | BC |
| G5 | POST | `api/Product/QueryProductList`、`QueryProductDetails`、`CreateProductProposal`、`UpdateProductData`、`DeleteProductProposalTemp`、`UploadProductImage`、`DeleteProductImage` | BC |
| G5 | GET／POST | `api/Video/CreateVideo`、`QueryVideo`、`TmpAdd`、`TmpQuery` | BC |
| G5 | POST | `api/TRH105/GetStationSyncJob` | B |
| 共用 | GET／POST | `api/Schedule/ExecuteJob` | B |
| G6 | GET／POST | `api/FileView/Index`、`RefreshFileView`、`Download`、`CreateDirectory`、`DeleteDirectory`、`DeleteFile` | BC |
| G6 | GET／POST | `api/Watch/WatchDog`、`GetLogFilesName`、`ReadLogFileName`、`DownloadLogFileName`、`TransactionErrorLog/Index`、`TransactionErrorLog/List`、`TransactionErrorLog/{id}/Resolve` | BC、M |
| G6 | GET | `api/Watch/RefreshDog` | B |
| G6 | GET | `api/Watch/TrhThrottle/Index`、`TrhThrottle/Status`、`TrhThrottle/History`、`TrhThrottle/ApiCallStats` | BC、M |
| G6 | GET | `api/ExceptionLogViewer/Index`、`QueryCategories`、`QueryDates`、`QueryEntries`、`Download` | BC |
| G6 | GET | `api/Test`、`api/test/page`、`api/test/whoami` | BC、M |
| G6 | POST | `api/test/mock/booking/s00451-retry`、`booking/genuine-failure`、`booking/multi-candidate-success`、`booking/compare-mode-cancel-loser`、`booking/love-seat-pairing`、`throttle/queue-and-replenish`、`throttle/degrade-fallback`、`throttle/cancellation`、`throttle/redis-auto-recovery`、`throttle/handler-pipeline`（10 個） | BC、M |
| G6 | GET | `api/test/teams/samples` | BC、M |
| G6 | POST | `api/test/teams/send-sample`（會實際發 Teams 訊息） | BC、M |
