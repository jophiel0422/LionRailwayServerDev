# 三份規劃文件於新版程式（bf36f18）的重新核對

- 核對日期：2026-12-03
- 比對範圍：`server_repo` `testing` 分支。STRANGLER_PLAN 寫明以 `6cf3ff9` 盤點；DB_DESIGN_AUDIT 的行號與 `5ab4921` 一致（例：`RR:1423-1432` 的錯表 UPDATE 在 5ab4921 為 1423/1428，在 6cf3ff9 為 1417/1422），故 DB 部分以 `5ab4921..bf36f18` 比對；OPTIMIZATION_BACKLOG 以 `6cf3ff9..bf36f18` 比對。
- 依據只有程式碼與本機 DB（查詢後已 `/db down`）。repo 內 `docs/`、`.github/`（含新增的 `docs/diff/*.md`）未讀取；程式註解中引用這些文件的字句不作為依據。
- 程式位置相對於 `server_repo/LionTech.InAPI.CENTCTRLAPI/`。縮寫：`RR`＝`Infrastructure/Repositories/Report/ReportRepository.cs`、`BJ`＝`Application/Services/Schedule/Jobs/BookingJob.cs`、`DI`＝`Infrastructure/DependencyInjection.cs`、`THR`＝`Infrastructure/Throttling/ITrhApiThrottle.cs`、`WSC`＝`Controllers/WatchDog/WatchServiceStatusController.cs`、`MON`＝`Application/HostedServices/TrhThrottleMonitorHostedService.cs`。
- 機密：`appsettings.json` 的 `Redis:ConnectionString`（第 59 行）含明文密碼，本文件只標位置。

## 重要前提更正：新版限流演算法不是 Token Bucket

commit 歷程是「固定時間窗 → Token Bucket（b039e7d）→ Token Bucket＋BurstCapacity（d2c2f38）→ 改回 Fixed Window Counter＋跨 pod 併發號誌（8d067c0 之後）」。HEAD 的實作是：

- 速率：Redis Lua `INCR` 以「目前 UTC 整秒」為 key 的固定時間窗，每秒 18 次（`Infrastructure/Throttling/RedisTrhRateLimiterStore.cs:26-53,73-74`、`appsettings.json:35`）。
- 併發：本機 `SemaphoreSlim` 20（`THR:121`）＋Redis Sorted Set 全域號誌 18、租約 60 秒（`Infrastructure/Throttling/ITrhConcurrencyLimiterStore.cs:40-49`、`THR:82`）。
- 降級：Redis 例外時改用本機 `FixedWindowRateLimiter` 每 pod 9 次、全域併發維度停用，10 秒後再試 Redis（`Infrastructure/Throttling/ITrhRateLimiterStore.cs:27-43`、`THR:75,170-191,244-254`）。
- d2c2f38 commit 訊息提到的 `BurstCapacity` 在 HEAD 已不存在；`MockIntegrationTestController.cs:40,469`、`wwwroot/trh-test.html:497`、`ITrhThrottleMetrics.cs:32,112,251` 仍寫 Token Bucket，與實作不符。

---

## 1. DB_DESIGN_AUDIT_20261202.md

未受影響：A-01、A-03～A-07、B-01～B-06、C-01～C-05、C-07、D-01、D-03、D-04、D-06、E-01～E-03、F-01～F-04、G-02、G-03、G-06、H-02、H-03、H-05～H-07、I-01、I-03、I-04、J-01～J-04、J-06、J-07、L-03～L-05 的問題本身仍成立、內容不需改（其中引用 `BJ`、`RR`、`ApiClientHelper.cs` 的行號有位移，統一列在最後一列）。

| 項目 | 原內容（一句） | 現況變化 | 證據（檔案:行號） | 文件需修正之處 |
|---|---|---|---|---|
| 1.1／1.2 總覽 | 29 張表；repo 內無建表腳本 | repo 新增 entity／repository `TrhThrottleMetricsHistory`（每分鐘寫一筆、保留 30 天），repo 內沒有建表 SQL。本機 DB 有這張表，是工作區 `db/patches/20261201_TrhThrottleMetricsHistory.sql` 依 entity 推導補建（型別、索引是推測），所以本機目前 30 張表 | `Domain/Entities/TrhThrottleMetricsHistory.cs:1-62`、`Infrastructure/Repositories/Throttling/TrhThrottleMetricsHistoryRepository.cs:15-79`、`MON:22,141-161`；本機 `sys.tables` 30 筆 | 1.1 加一列「監控：TrhThrottleMetricsHistory」，註明 repo 無 DDL、本機為推導補建；表數改 30（註明其中 1 張是本機補建） |
| L-01 DDL 不在版本控制 | 結構只存在各環境 DB | 新增兩個 L-01 案例：①`TrhThrottleMetricsHistory` 無建表 SQL；②程式註解說測試區已請 DBA 建 `IX_ApiCallLog_RequestAt (requestAt) INCLUDE (transCode)`，repo 無腳本，本機 DB 也沒有（ApiCallLog 只有 PK 與 `IX_ApiCallLog_transCode(transCode, requestAt)`）。正式區是否有此索引未知，程式以 try/catch 降級處理 | 索引：`Infrastructure/Repositories/Logging/ApiCallLogRepository.cs:93-95`、`Application/Interfaces/Repositories/Logging/IApiCallLogRepository.cs:38-42`、commit de7b6ae 訊息；本機 `sys.indexes` 查詢結果 | L-01「問題」補這兩例，說明「程式已依賴某環境手動建立的索引」；階段 0 baseline 要涵蓋新表與此索引 |
| G-05 無用或不匹配的索引 | ApiCallLog 的 IX(transCode, requestAt) 沒有查詢使用 | 新增兩支查詢 `WHERE transCode LIKE 'TRH%' AND requestAt >= … < …`，`SUM(CASE WHEN apiSuccess …)`，由匿名 Dashboard 端點呼叫，查詢區間最長 30 天。既有 IX(transCode, requestAt) 可對 `LIKE 'TRH%'` 做範圍搜尋，不再是「無人使用」；測試區新增的 `IX_ApiCallLog_RequestAt` 只 INCLUDE transCode，兩支查詢都要讀 `apiSuccess`，兩個索引都不涵蓋，仍需回表 | `ApiCallLogRepository.cs:87-131`、`WSC:256-271,283-298,362-391` | G-05 改寫 ApiCallLog 這段：現有兩個索引都不涵蓋新查詢；建議只留一個 `(requestAt) INCLUDE (transCode, apiSuccess)`，評估刪掉 `(transCode, requestAt)`；證據加上述行號 |
| C-06／新問題：日報明細查詢重複列 | 報表明細是 Ticket 的快照 | `QueryDailySettlementDetailAsync` 從 `SELECT *` 改成 LEFT JOIN Ticket（以 extOrderNo＋traOrderNo）→ Order → Request → opagm20 取 bookOrdrNo、申請人。同一個 (extOrderNo, traOrderNo) 在 Ticket 有多張票（一批最多 9 張共用），JOIN 後明細會重複。本機實測：全表 3,659 列 JOIN 後變 21,582 列；以 2026-10-01～12-31、internal 篩選，1,801 列變 12,962 列；單一明細列最多對到 13 張票。Service 未去重，`rowCount` 也跟著膨脹 | `RR:839-866`、`Application/Services/Report/ReportService.cs:119-124`；本機查詢（Ticket 有 821 組 (extOrderNo, traOrderNo) 對應多列） | 新增一項（建議歸 C-06 或 A-04 旁）：明細與 Ticket 沒有可用的一對一鍵（明細有 seatUUID、tktNo），JOIN 造成列數倍增，屬「快照表與來源表無參照」的直接後果；也列入 G-01 證據（JOIN 欄位 extOrderNo/traOrderNo 在 Ticket 只有 filtered unique index，不帶相同 filter 的查詢用不到） |
| D-05 Entity 與 DB 不一致 | Entity 有 DB 沒有的欄位、借用其他表 Entity | `ReportDetailDailyTrans` entity 新增 `bookOrdrNo`、`applicant`、`applicantNo`，DB 表沒有這三欄（本機確認），值來自上面的 JOIN。INSERT 用明確欄位清單，不會寫壞，但 entity 同時當表結構與讀取模型 | `Domain/Entities/ReportDetailDailyTrans.cs:39-42,181-189`、`RR:216-311`（INSERT 不含新欄位） | D-05 證據補此例 |
| D-02／J-05 員編型別 | stfn_stfn varchar(20) 與 applicantNo nvarchar(10) JOIN 有隱含轉換 | 多一處同樣的 JOIN：`req.applicantNo = op.stfn_stfn` | `RR:848` | J-05、D-02 證據加 `RR:848` |
| K-01／K-02 時間 | DB 時鐘與程式時鐘混用；全用 datetime | 新表 `recordedAt` 存 UTC（`DateTime.UtcNow`），ApiCallLog `requestAt` 存主機本地時間（`DateTime.Now`），Dashboard 用 `TimeZoneInfo.Local` 互轉後依分鐘對齊。全庫第一次出現「存 UTC」的欄位，時區規則由 entity 註解說明，欄位本身看不出 | `MON:143`、`Infrastructure/HttpClients/Core/ApiClientHelper.cs:77`、`WSC:283-298`、`TrhThrottleMetricsHistory.cs:14` | K-01 補「新表改存 UTC，與其他表本地時間並存」；K-02 註明新表仍未定義型別（無 DDL） |
| I-02 Log 沒有保存期限 | Log 表全程式沒有刪除 | 新表 `TrhThrottleMetricsHistory` 有 30 天清除（每小時第 0 分執行 DELETE），是全庫第一個有清除機制的紀錄類表；ApiCallLog 等仍沒有 | `MON:22,159-161`、`TrhThrottleMetricsHistoryRepository.cs:61-69` | I-02 加註此例可作為其他 Log 表的範本（需配合 `recordedAt` 索引） |
| L-02 NOLOCK | 大量 WITH (NOLOCK) | 新表查詢沿用 NOLOCK | `TrhThrottleMetricsHistoryRepository.cs:50` | 可不改；若要完整可在證據補一筆 |
| H-01 報表公式 | 日 Trans 的 totalRefundTktPrice 只加 refundTktPrice，月／季加四項 | 5ab4921 之後 RR 公式沒有變；內容仍成立。補充：月 Bording／季 Bording 用 `refundFee+changeFee` 版，月 Trans／季 Trans 用 `refundTktPrice+finalPriceExchange` 版，日 Bording 用 `refundFee+changeFee` 版，日 Trans 只加 refundTktPrice，共三種公式 | `RR:617-623,738-739,913-917,1074-1079,1201-1204,1360-1365` | 可選：把「三種公式」寫清楚，行號更新 |
| 行號位移（多項） | — | `RR` 在 843 之後 +5（例：`RR:888-929`→893-934、`1423-1432`→1428-1437、`1581`→1586、`1579`→1584、`1573`→1578）；`BJ`：57→58、103→101、149→147、200→198、225→224、295-296→304-305、345→357、352→364、363-371→375-383、1272→1313、1286→1327、1373→1414、1383→1424（32 不變）；`ApiClientHelper.cs`：72→75、111-114→114-117、133-134→136-137、225→230 | `git diff -U0 5ab4921..bf36f18` 各檔 hunk；抽查 BJ 的 `TimeoutMin`（32）、`CancelledTktOrderStatus`（58）、`AllowConcurrent`（101）、`UpdateTrnNoAsync`（1313）、`tktOrderStatus ?? CancelledTktOrderStatus`（1424）內容相符 | 依此批次更新 A-03、A-04、B-01、B-02、C-01、C-02、D-02、D-05、F-01、G-04、H-01～H-05、I-01、J-04、K-01 的行號 |

---

## 2. OPTIMIZATION_BACKLOG.md

未受影響：OPT-002、OPT-004、OPT-007（內容不變，L-01 新案例見第 1 節，可補為「現況」佐證）、OPT-008、OPT-009、OPT-010。

| 項目 | 原內容（一句） | 現況變化 | 證據（檔案:行號） | 文件需修正之處 |
|---|---|---|---|---|
| OPT-001 前置檢查集中 | 權限檢查散在各處 | 新增匿名端點仍逐一在方法上加 `[AllowAnonymous]`（Watch/TrhThrottle 4 支、test/mock 10 支）。`TrhAllowAnonymousConvention` 的 Test 規則只認控制器名稱等於 `Test`，新的 `MockIntegrationTest`、`TeamsNotificationTest` 不適用：前者靠方法 attribute 匿名，後者要登入，同屬測試控制器卻規則不同 | `Common/Auth/TrhAllowAnonymousConvention.cs:55-62`、`Controllers/Test/MockIntegrationTestController.cs:55-56` 等、`Controllers/Test/TeamsNotificationTestController.cs:13-15,34,55` | 「現況」補一句：匿名判定有三種來源（名稱規則、設定、方法 attribute），新增端點的驗證結果不一致 |
| OPT-003 單號規則 | 兩份規則，程式版 `VARCHAR(5)` 會溢位 | 程式版已改 `VARCHAR(10)`，溢位修掉；兩份規則並存、`RIGHT(...,5)` 截位仍在 | `Infrastructure/Repositories/Request/RequestRepository.cs:97`、`Infrastructure/Repositories/Request/OrderRepository.cs:35`（commit db8e0c7／72e8e61） | 「現況」改為「已改 VARCHAR(10) 不再溢位；仍有兩份規則」 |
| OPT-005 狀態碼 | 預期錯誤也回 500 | 新端點不一致：History 失敗回 500 並把 `ex.Message` 放進回應；ApiCallStats 失敗回 200、msgDesc「查詢失敗」 | `WSC:245,352,419` | 可補為新例，並註明匿名端點回傳例外訊息 |
| OPT-006 重複註冊 | Teams 註冊兩次、空的 AddInfrastructure() | 問題仍在，行號位移：`Program.cs:119,122`（原 118,121）、`:86`、`:179`（原 178）。另 `ITrhApiThrottle` 的註冊從 Program.cs 移到 `DI:108` 附近 | `Program.cs:86,119,122,179`、`DI:45-48` | 更新行號 |
| OPT-008 追蹤編號 | 請求、job、電文間沒有共同編號 | 未改善。新監控把 ApiCallLog 當「真實呼叫次數」來源，但 ApiCallLog 一個邏輯呼叫只寫一筆（重試只記 retryCount），`requestAt` 是排隊前的時間 | `ApiCallLogRepository.cs:87-131`、`ApiClientHelper.cs:77` | 不需改；與 OPT-014 一起註記 |
| OPT-011 機密 | 機密放 appsettings | 新增 Redis 連線字串（含密碼）放 `appsettings.json` 並已 commit；`Redis:ENV` 預設 `test`，正式區要手動改為 `prod`，忘了改時正式與測試共用同一組限流 key。Redis 連線在 DI 註冊時建立，沒有啟動檢查 | `appsettings.json:54-60`（值不列）、`Infrastructure/Throttling/RedisOptions.cs:18`、`DI:90-95` | 「現況」補 Redis 密碼與 ENV 預設值兩項；「注意」的輪換清單加 Redis 密碼 |
| OPT-012 job 執行權 | 兩套鎖各寫各的 | 多了第三套：`TrhThrottleMonitorHostedService` 用 Redis `SET NX`＋TTL 50 秒當 leader 鎖，不釋放、不比對持有者；各 pod 的計時器沒對齊，TTL 50 秒短於週期 60 秒，可能同一分鐘兩個 pod 都執行（多寫一筆歷史、重複檢查）。Redis 未設定時各 pod 全部執行（類別註解寫「跳過」，與程式不符）。它直接呼叫 `TrhThrottleAlertJob.RunAsync`，不經 `SchedulerRunner`，不寫 JobRunLog；同一個 job 也能經 `api/Schedule/ExecuteJob` 觸發，兩條路徑的互斥不共用。2.2 節「唯一的 BackgroundService」已不成立 | `MON:15-17,24-25,61-64,95-117,174-190`、`Application/Services/Schedule/Jobs/TrhThrottleAlertJob.cs:43-45` | 「現況」加第三套鎖；建議方向 A／B 要涵蓋 hosted service |
| OPT-013 限流 | 只有 BookingJob 使用、重試不扣額度、各主機各算 | 大幅改變，對照見下方表 2-1 | 見表 2-1 | 「現況」整段改寫；「建議」標記已完成／未完成；「做法：以 DB 預約送出時間」改為替代方案（或說明為何仍要改） |
| OPT-014 呼叫紀錄 | ApiCallLog 結束後才寫、重試合併一筆、只有 (transCode, requestAt) 索引 | 寫入方式未變。變化：①ApiCallLog 多了讀取者（匿名 Dashboard 兩支查詢，最長 30 天區間）；②測試區手動加 `IX_ApiCallLog_RequestAt`，repo 無腳本；③`ApiClientHelper` 在重試耗盡時打 Redis 計數；④本機 ApiCallLog 由 2 筆變 5 筆。Dashboard 標示的「真實呼叫次數」不含重試，與實際送出次數不同 | `WSC:283-298,391`、`ApiCallLogRepository.cs:87-131`、`ApiClientHelper.cs:153,263,281` | 「現況」索引描述改為「各環境不一致」；「移轉」補：Dashboard 依賴 ApiCallLog，替換時要改讀 `TrhCallAttempt`；`TrhCallAttempt` 正好能提供「含重試的實際送出次數」，可寫為此表的動機之一 |
| OPT-015 時間 | 三種取得現在時間的寫法 | 新增第四種：純 `DateTime.UtcNow` 寫入 DB（`TrhThrottleMetricsHistory.recordedAt`），程式內 `DateTime.UtcNow` 出現次數由 3 增為 15；Dashboard 依 `TimeZoneInfo.Local` 換算 ApiCallLog 本地時間。限流視窗以各 pod 的 UTC 整秒切分（不用 Redis TIME），也依賴主機時鐘 | `MON:143`、`WSC:283-292`、`RedisTrhRateLimiterStore.cs:72-74` | 「現況」表加一列「DateTime.UtcNow（存 UTC）」；「影響」補限流視窗依賴主機時鐘 |

### 表 2-1　OPT-013 原文與新實作對照

| 項目 | 原內容（一句） | 現況變化 | 證據（檔案:行號） | 文件需修正之處 |
|---|---|---|---|---|
| 現況「只有 BookingJob 使用」 | 其他功能直接呼叫台鐵不經限流 | 已解決：`TrhThrottleHandler` 掛在全部 14 個 `AddTrhHttpClient`（TRH001～009、101～105）；BookingJob 移除自己的閘門 | `DI:112-169,281-282`、`Infrastructure/HttpClients/Handlers/TrhThrottleHandler.cs:19-25`、`BJ:1451-1465`（Call 系列不再取許可） | 刪除此列或標「已解決」 |
| 現況「重試不計次數」 | 許可只取一次 | 已解決：handler 在 resilience handler 內層，每次實際送出（含重試）都重新取許可 | `DI:279-282` | 同上 |
| 現況「超限時各自重試」 | 收到 S00450 時各自退避 | 未解決，而且 S00450 現在被加進可重試條件，只記計數與告警，沒有整體降速 | `DI:246-248,260-263`、`Infrastructure/HttpClients/Handlers/TrhConnectionLimitDetector.cs:13-37` | 保留，補「S00450 已列為可重試」 |
| 現況「每台主機各算各的」 | 限流在程序記憶體內 | 正常時已解決（Redis 共用計數＋全域併發號誌）；Redis 故障時回到各算各的，見下方「降級」列 | `RedisTrhRateLimiterStore.cs:26-53`、`ITrhConcurrencyLimiterStore.cs:40-49` | 改寫 |
| 現況「數值與註解不符」 | 註解 20／20、程式 8／8 | 數值改由設定：每秒 18、本機併發 20、全域併發 18、降級每 pod 9。新的不符在演算法名稱（見本文件開頭） | `appsettings.json:35-42` | 改寫為演算法名稱不符 |
| 現況「重試期間佔住連線許可」 | 退避等待不釋放 | 已解決：許可只包住單次送出，退避在外層 | `TrhThrottleHandler.cs:23-24` | 標「已解決」 |
| 現況「排隊無上限」 | QueueLimit = int.MaxValue | 沒有明確上限，但等待時間被單次逾時（5 秒）截斷，詳見下方「缺陷 1」 | `DI:276`、`THR:223-278` | 改寫 |
| 建議 1 同一閘門、重試之內 | handler 層、每次送出都取許可 | 已涵蓋 | 同上 | 標「已實作（2026-12-01 起）」 |
| 建議 2 跨主機共用 | DB 預約、單一程序、Redis、平均分配四選一 | 選了 Redis 分散式限流；Redis 成為新的基礎設施相依 | `DI:90-103`、`csproj` 新增 StackExchange.Redis | 改寫為「已採用 Redis」；DB 預約方案降為替代方案，或說明要換掉的理由 |
| 建議 3 留餘裕、平均送出 | 每秒 16～18；一秒內平均放行 | 餘裕有（18）；平均放行沒有：固定時間窗允許整秒開頭一次放 18 個，等待者被安排在「下一整秒＋5～30ms」醒來，請求反而集中在每秒開頭。我方以各 pod UTC 整秒切窗，台鐵的窗口相位未知，跨越我方窗口邊界的 1 秒內最多可送出 36 次 | `THR:298-310`、`RedisTrhRateLimiterStore.cs:72-74` | 註明「未做平均放行；固定窗邊界最多 2 倍」 |
| 建議 4 優先順序 | TRH002／003 高、即時請求中、TRH001 與同步低 | 未實作：所有電文共用同一把 key，等待者以輪詢＋jitter 搶額度，不是先到先得，也沒有分級 | `THR:73-74,229-278` | 保留為待辦 |
| 建議 5 S00450 整體降速 | 閘門暫時降速再調回 | 未實作；只計數、達門檻發 Teams | `DI:260-263`、`TrhThrottleAlertJob.cs` | 保留為待辦 |
| 建議 6 重試預算 | 重試總量上限、檢討 TRH002 200 次 | 未實作：TRH002 仍 200 次／1800 秒；其餘 10 次／60 秒；沒有全域重試預算。連線許可在退避時釋放（此點已完成） | `DI:118-122,177-183` | 拆成「已完成：退避釋放許可」「未完成：重試預算、TRH002」 |
| 建議 7 即時請求等待上限 | 排隊數秒即回系統忙碌 | 未實作：沒有快速失敗，只會被單次 5 秒逾時打斷後重試，最長到整體 60 秒 | `DI:214,276` | 保留 |
| 建議 8 減少呼叫次數 | 合併、快取 | 未變（`MaxTicketsPerBatch = 9`） | `BJ:42` | 不需改 |
| 建議 9 監控 | 排隊時間、每秒送出次數、S00450 次數 | 部分完成：有降級狀態、S00450／WAF／連線層失敗／重試耗盡計數、等待次數、峰值使用率、滿載秒數、全域併發數，每分鐘存歷史表，Teams 告警與 Dashboard。缺：排隊等待時間、含重試的實際每秒送出次數 | `Infrastructure/Throttling/ITrhThrottleMetrics.cs`、`MON:133-167`、`WSC:207-416` | 改為「部分完成」並列缺項 |
| 降級時跨主機額度 | （文件只列各主機各算） | Redis 例外時每 pod 改每秒 9 次，設定註解寫「目前 2 個 pod，打對折」：台數寫死在設定值，擴充到 3 台以上就超量；只有部分 pod 連不到 Redis 時（一台 18 共用＋一台 9）合計可到 27；全域併發維度同時失效，只剩每 pod 20 | `appsettings.json:38-39`、`THR:122-124,170-175,237` | 新增此列 |
| 降級時的監控 | — | 降級狀態與所有失敗計數都寫在 Redis，Redis 故障時這些寫入是 no-op（類別註解明說），告警 job 也從 Redis 讀，所以「Redis 整個掛掉」這種降級反而偵測不到，只能偵測單一 pod 連不上 | `ITrhThrottleMetrics.cs:7-9,224-238,318-331` | 新增此列 |
| 會改變狀態的電文是否自動重試 | Phase 0 寫「不在 HTTP 層自動重試」 | 會。所有 TRH client 共用同一套重試：`IsTransient`（含單次逾時）、WAF、S00450 都重試，TRH001／002／003／005／007 也不例外。已送達台鐵但我方逾時的請求會以同一份內容重送；依台鐵規格（S10120 重複檢核，見本工作區 OPT-014）通常不會重複生效，但我方會收到 S10120 而判為失敗，與台鐵實際狀態不一致 | `DI:112-169,225-248` | 新增此列，並連到 OPT-009／OPT-014 |
| 缺陷 1：排隊時間吃掉單次逾時 | — | 限流 handler 在單次逾時（5 秒）之內，排隊時間算進這 5 秒。排隊久的請求留給實際 HTTP 的時間變短，送出後更容易在台鐵處理中被逾時取消，接著重試，增加上一列「結果不明」的機率。排隊中被逾時時記成「連線層傳輸性失敗」，監控會誤報 | `DI:276,279-282,264-269` | 新增；建議把限流移到單次逾時之外、重試之內，或單次逾時只計 HTTP 送出時間 |
| 缺陷 2：Redis 逾時不受取消控制 | — | `ScriptEvaluateAsync` 沒帶 CancellationToken，Redis 卡住時要等 StackExchange.Redis 自身逾時（預設約 5 秒）才進入降級，這段期間所有台鐵呼叫一起卡住，並觸發上一列的逾時重試（依程式推論，未實測） | `RedisTrhRateLimiterStore.cs:96-99`、`ITrhConcurrencyLimiterStore.cs:68-71` | 新增，標「推論」 |
| 待確認事項 | 他系統共用 ID、台鐵窗口算法、SIT 與正式 ID、正式區台數 | 四項在程式中都沒有答案。設定註解寫「目前 2 個 pod」、程式註解宣稱台鐵是整秒重置，都是開發者的說法，沒有規格或量測佐證 | `appsettings.json:31-39`、`ITrhRateLimiterStore.cs:9-10` | 保留四項，新增「Redis 在正式區的高可用與 ENV 設定」 |

---

## 3. STRANGLER_PLAN.md

端點數：6cf3ff9 為 109 個（以 `[Http*]` attribute 計，與文件一致），bf36f18 為 130 個，新增 21、移除 0。

| 項目 | 原內容（一句） | 現況變化 | 證據（檔案:行號） | 文件需修正之處 |
|---|---|---|---|---|
| 2.1 端點總數 | 共 109 個 | 130 個（+21） | 各控制器 `[Http*]` 計數 | 標題改 130 |
| 2.1 新類別：例外 log 檢視 | — | 新控制器 `api/ExceptionLogViewer/*` 5 支：`Index`、`QueryCategories`、`QueryDates`、`QueryEntries`、`Download`，讀主機上的例外 log 檔。控制器名稱不在匿名設定內，需 Cookie 登入 | `Controllers/Logging/ExceptionLogViewerController.cs:10,29,53,63,80,102` | 新增一列「內部工具：例外 log 檢視｜`api/ExceptionLogViewer/*`｜5｜內部人員（`exceptionLogView.html`）｜Cookie」，群組 G6 |
| 2.1 內部工具：監控 | `api/Watch/*` 10 支，匿名 | 14 支（+4）：`TrhThrottle/Index`、`TrhThrottle/Status`、`TrhThrottle/History`、`TrhThrottle/ApiCallStats`，全部匿名。History、ApiCallStats 對 DB 查最長 30 天（ApiCallStats 是 ApiCallLog 的 GROUP BY），等於讓匿名使用者能觸發較重的 DB 查詢 | `WSC:207-208,233-234,256-257,362-363` | 端點數改 14，呼叫者加 `trhThrottleStatus.html`；G6 風險說明補匿名重查詢 |
| 2.1 測試 | `api/Test`、`api/test/sftp/*` 3 支 | 15 支（+12）：`api/test/mock/*` 10 支（booking 5、throttle 5，方法上 `[AllowAnonymous]`，用記憶體內假物件，不連 DB／台鐵／Redis）；`api/test/teams/samples`、`send-sample` 2 支（需 Cookie，`send-sample` 會實際發 Teams 訊息）。這些測試控制器會跟著正式版部署，沒有環境判斷 | `Controllers/Test/MockIntegrationTestController.cs:46,55-622`、`Controllers/Test/TeamsNotificationTestController.cs:14,34,55` | 端點數改 15；驗證欄改「匿名（A）／Cookie」；群組 G6 |
| 2.2 背景處理 | 觸發方式三種；`JobTriggerConsumerHostedService` 是唯一的 BackgroundService | 新增第四種：`TrhThrottleMonitorHostedService` 每分鐘自行執行 `TrhThrottleAlert` 並寫歷史快照，以 Redis 鎖選一個 pod，不經 SchedulerRunner、不寫 JobRunLog | `Program.cs:90`、`MON:12-17,47-125` | 「觸發方式」加第 4 項；刪「唯一的」 |
| 2.2 Job 表 | 7 個 job | 新增 `TrhThrottleAlert`：不可併發、無台鐵電文、讀 Redis 計數、發 Teams 告警；也可經 `ExecuteJob` 觸發。歷史表 `TrhThrottleMetricsHistory` 由 hosted service 寫，不是 job 本身寫。`Booking` 的「台鐵電文」不變，但限流改由 HTTP pipeline 處理；TRH001 回 S00451 時整單改為待重試（status 6） | `TrhThrottleAlertJob.cs:43-45,162-172`、`BJ:275-283,350-358,1138` | 新增一列 `TrhThrottleAlert`（群組：Phase 0 共用，與限流閘門一起；監控頁屬 G6） |
| 2.6 其他外部相依 | SERP、Teams、檔案目錄、DataProtectionKeys、InApi 套件 | 新增 Redis（限流計數、全域併發、監控計數、leader 鎖），未設定時退回本機限流；Teams 使用者多了 `TrhThrottleAlertJob`、`TeamsNotificationTestController` | `DI:78-103`、`appsettings.json:54-60` | 新增 Redis 一列；Teams 列補使用者 |
| 2.7 資料表 | 列出現有表與群組 | 新增 `TrhThrottleMetricsHistory`（repo 無 DDL、本機為推導補建），寫入者 `TrhThrottleMonitorHostedService`，讀取者 `api/Watch/TrhThrottle/History`；ApiCallLog 多了讀取者 Watch Dashboard（本機列數 5）；`ReportDetailDailyTrans` 查詢改 JOIN Ticket／Order／Request／opagm20 | `TrhThrottleMetricsHistoryRepository.cs`、`WSC:283-298,391`、`RR:843-850` | 新增一列「TrhThrottleMetricsHistory｜本機補建｜監控 hosted service、Watch｜共用（Phase 0 限流）」；ApiCallLog 讀寫者補 Watch；G2 註明日報明細現在依賴 G4 的表 |
| 3 群組 | G1～G6 定義 | 新端點與 job 的歸屬：ExceptionLogViewer、Watch/TrhThrottle、test/mock、test/teams 歸 G6；`TrhThrottleAlert` job、`TrhThrottleMonitorHostedService`、Redis 限流元件歸 Phase 0「共用台鐵 client」；日報明細查詢仍是 G2，但讀 G4 的 Ticket／Order／Request | 同上 | G2「共用狀態」補「讀 Ticket／Order／Request」；G6 內容補例外 log 檢視、限流監控頁、mock 整合測試 |
| 4 Phase 0「共用台鐵 client」 | 所有台鐵呼叫經同一個限流閘門（含重試、跨主機、依優先順序） | 「同一閘門」「含重試」「跨主機」舊程式已做到（Redis 固定時間窗 18／秒＋全域併發 18）；「依優先順序」沒做；「會改變狀態的電文不在 HTTP 層自動重試」與現況相反（全部重試） | 見第 2 節表 2-1 | 改寫為：「沿用現有 `TrhThrottleHandler`／`ITrhApiThrottle`（Redis）作為閘門；新 client 要補：①優先順序；②S00450 整體降速；③限流移到單次逾時之外；④會改變狀態的電文不在 HTTP 層重試；⑤即時請求排隊上限；⑥Redis 降級額度依實際台數計算或改為降級時拒絕；⑦降級時的監控不依賴 Redis」。對應欄補 OPT-013 新列 |
| 4 Phase 0「設定與機密」 | 機密不放 appsettings | Redis 密碼已進 appsettings，`Redis:ENV` 需各環境設定 | `appsettings.json:54-60` | 對應項目補 Redis |
| 4 Phase 0「job 執行權」 | 同一份工作只有一個執行者 | 新增 hosted service 的 Redis leader 鎖，需一併納入 | `MON:170-190` | 補一句 |
| 5 替換順序 G6 | 測試頁、台鐵電文直通可直接停用 | 測試類多了 12 支（含會發 Teams 的 `send-sample`），且 `trh-test.html` 依賴 mock 整合測試端點 | 同 2.1 | 「能停用的直接停用」補新增的測試控制器 |
| 7 規則「只有 5 個測試檔」 | repo 只有 5 個測試檔 | 6 個（新增 `TrhApiThrottleTests.cs`），另有以 HTTP 端點形式存在的 mock 整合測試 | `LionTech.InAPI.CENTCTRLAPI.Tests/Infrastructure/Throttling/TrhApiThrottleTests.cs` | 改 6，並註明 mock 整合測試在正式程式內 |
| 8 待確認 | Q1～Q8 | 新增：Q9 正式區 Redis 的位置、高可用、`Redis:ENV` 是否已設 prod；Q10 測試區手動建立的 `IX_ApiCallLog_RequestAt` 是否已同步正式區；Q11 新的匿名監控端點與測試控制器在正式區是否需要 | — | 新增 Q9～Q11 |
| 附錄 A | 端點清單 | 加入下列 21 支（群組 G6）：`api/ExceptionLogViewer/Index`、`QueryCategories`、`QueryDates`、`QueryEntries`、`Download`（GET，需登入）；`api/Watch/TrhThrottle/Index`、`Status`、`History`、`ApiCallStats`（GET，A）；`api/test/mock/booking/s00451-retry`、`genuine-failure`、`multi-candidate-success`、`compare-mode-cancel-loser`、`love-seat-pairing`、`api/test/mock/throttle/queue-and-replenish`、`degrade-fallback`、`cancellation`、`redis-auto-recovery`、`handler-pipeline`（POST，A）；`api/test/teams/samples`（GET）、`send-sample`（POST），需登入 | 同 2.1 | 依此補列；`api/Watch/*` 那列改為 14 支 |
