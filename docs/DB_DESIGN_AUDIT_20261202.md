# 資料表設計盤點（重構前基礎）

- 盤點日期：2026-12-02
- 版本說明：初版行號對應 `server_repo` `5ab4921`。2026-12-03 已依 `bf36f18` 複核並更新（新增 H-08，修改 1.1、1.3、D-02、D-05、G-05、I-02、J-05、K-01、K-02、L-01、L-02 與第 3、4、6 節，行號批次更新），複核彙總見 [RECHECK_20261203.md](RECHECK_20261203.md)，逐項證據見 [recheck_20261203/recheck_plans.md](recheck_20261203/recheck_plans.md)。2026-12-07 補充 D-02 的員編、組別兩列。
- 依據：本機 DB `Centctrl` 的實際結構（由測試站 dump `CentralAPI_DB.sql` 還原，29 張表；另有 1 張 `TrhThrottleMetricsHistory` 是本工作區依 entity 補建，共 30 張）、`server_repo` 程式碼（`testing` 分支）、本工作區既有文件（[CODE_REVIEW_ISSUES_20261127.md](CODE_REVIEW_ISSUES_20261127.md)、[OPTIMIZATION_BACKLOG.md](OPTIMIZATION_BACKLOG.md)、[STRANGLER_PLAN.md](STRANGLER_PLAN.md)）。repo 內的 schema 文件不採用（已證實與實際 DB 不符）。
- 範圍：盤點現有資料表的設計問題、影響與在「現有表」範圍內的優化作法。不設計新資料表；問題的根本解若需要新表，只標註「需重新設計」，留待後續。
- 資料筆數、狀態分佈等數字來自本機測試資料，只用來佐證現象，不代表正式區規模。
- 程式位置相對於 `server_repo/LionTech.InAPI.CENTCTRLAPI/`。縮寫：`BJ` = `Application/Services/Schedule/Jobs/BookingJob.cs`、`RR` = `Infrastructure/Repositories/Report/ReportRepository.cs`、`RS` = `Application/Services/Report/ReportService.cs`。

---

## 1. 總覽

### 1.1 資料表現況

| 群組 | 資料表 | 本機列數 | 主要問題 |
|---|---|---|---|
| 需求單 | Request、RequestLeg、RequestTicketNeed | 603／746／1,226 | 狀態語意混用、重複欄位組、冗餘計數、缺索引 |
| 訂單／票 | Order、Train、Ticket | 558／594／4,032 | Ticket 一列混放訂位退換票、狀態可為 NULL 使唯一索引失效、Order 無狀態、Ticket 與 Train 無法建 FK |
| 報表 | ReportDaily*／ReportDetailDaily*／ReportMonth*／ReportQuarter*／ReportManualRefund | 2～3,659 | 無唯一鍵、日月季三份各自計算、欄位集合與型別不一致、明細表無索引 |
| 商品 | TrhProduct、TrhProductDesc、Video | 71／79／0 | 審核欄位組重複、狀態值與註解不符、價格存文字、多值存在單一欄位 |
| 主檔 | SystemCodes、TraStaid、train_fare、opagm20 | 200／484／92,906／23,534 | 語系放進 PK、票價表無自然鍵、外部同步表來源不明 |
| 排程／Log | ScheduledJobState、JobRunLog、ApiCallLog、TransactionErrorLog、SftpLog、FilesLog | 0～10 | 無保存期限、明文個資、鎖無持有者、索引與查詢不匹配 |
| 監控（bf36f18 新增） | TrhThrottleMetricsHistory | 本機補建，列數無參考價值 | repo 只有 entity／repository、沒有建表 SQL；本機由工作區 `db/patches/20261201_TrhThrottleMetricsHistory.sql` 依 entity 補建。每分鐘寫一筆、保留 30 天，`recordedAt` 存 UTC（L-01、K-01、I-02） |
| 框架 | DataProtectionKeys | 1 | 金鑰未加密、無過期清除 |

資料表共 30 張（dump 還原 29 張＋本機補建 1 張）。

### 1.2 全庫共通現象

| 項目 | 現況 |
|---|---|
| CHECK 約束 | 0 個 |
| FK | 6 個（Order→Request、RequestLeg→Request、RequestTicketNeed→Request、Ticket→Order、Train→Order、TrhProductDesc→TrhProduct），全部 NO ACTION |
| 唯一約束（PK 以外） | 7 個，其中 Ticket 3 個為 filtered index |
| view／procedure／trigger／function | 0 個 |
| sequence | `seq_Request`、`seq_Order`（bigint、不循環；dump 未含，本機由腳本補建） |
| 時間型別 | 全部 `datetime`，預設值 `GETDATE()`（新表 `TrhThrottleMetricsHistory` 無 DDL，型別未定義） |
| rowversion | 0 個 |
| 隔離層級 | READ_COMMITTED_SNAPSHOT 關閉（本機；正式區未確認）。程式大量使用 `WITH (NOLOCK)` |
| 命名 | camelCase、PascalCase、snake_case、`stfn_` 前綴並存 |
| DDL 管理 | repo 內無建表腳本；結構只存在各環境 DB 本身（見 OPTIMIZATION_BACKLOG OPT-007）。bf36f18 新增的資料表與索引同樣沒有腳本（L-01） |

### 1.3 問題嚴重度分佈

| 類別 | 高 | 中 | 低 |
|---|---|---|---|
| A 完整性約束 | 4 | 4 | 0 |
| B 狀態與代碼 | 3 | 2 | 1 |
| C 正規化與冗餘 | 2 | 4 | 1 |
| D 型別與長度 | 1 | 4 | 1 |
| E 單號與鍵 | 0 | 2 | 1 |
| F 並行控制欄位 | 2 | 2 | 0 |
| G 索引 | 1 | 4 | 1 |
| H 報表表 | 4 | 3 | 1 |
| I Log 與個資 | 1 | 3 | 0 |
| J 商品與主檔 | 0 | 5 | 2 |
| K 時間 | 0 | 2 | 0 |
| L 命名與結構管理 | 0 | 2 | 3 |

嚴重度定義：高＝已經或很可能造成資料錯誤、重複、遺失或個資外洩；中＝增加錯誤機率、拖慢查詢或讓維護困難；低＝可讀性與一致性問題。

2026-12-03 複核：H 類新增 H-08（高）；其餘項目嚴重度不變。

2026-12-04：A 類新增 A-08（中）。

---

## 2. 問題清單

每項格式：問題、證據、影響、優化作法。「優化作法」限於調整現有表（約束、索引、型別、欄位、寫法）；需要拆表或新表才能根治的，標「需重新設計」。

### A. 完整性約束

#### A-01【高】Ticket 狀態可為 NULL，使唯一索引對 NULL 列失效

- 問題：Ticket 的三個唯一索引都是 filtered index，條件為 `tktSeatStatus <> 6 AND <> 7 AND <> 8 AND <> 23 AND <> 24`。`tktSeatStatus` 允許 NULL，NULL 列不滿足 `<>` 條件，因此完全不受唯一保護。
- 證據：`Ticket.tktSeatStatus int NULL`；索引 `UX_Ticket_passenger`、`UX_Ticket_extOrder_customer`、`UX_Ticket_traOrderNo`。台鐵回應 DTO 是非 null 的 `int`，但寫入路徑沒有保證欄位一定有值。
- 影響：狀態寫入缺值時，同一旅客同方向可以有多張有效票，防重複購票的最後一道防線失效。
- 優化作法：先清查 NULL 列，再改為 `NOT NULL`（必要時給預設值，例如草稿狀態）。

#### A-02【高】「有效票」的定義在索引與各查詢間不一致

- 問題：filtered index 把 6、7、8、23、24 視為「不佔唯一槽」，但各查詢對有效票的認定各不相同。
- 證據：
  - 已確認旅客：`IN (5, 8, 99)`（`Infrastructure/Repositories/Request/TicketRepository.cs:277`）
  - 旅客數：`NOT IN (23, 24)`（`Infrastructure/Repositories/Orders/OrdersRepository.cs:106`）
  - 已訂張數：`IN (5, 6, 7, 8, 23, 24, 99)`（`Infrastructure/Repositories/Request/QueryBookingTimeAndBookedCount/QueryBookingTimeAndBookedCountRepository.cs:45`），已取消（7、24）也算成已訂
  - 索引不排除 9（已註銷）、10（逾期未付款）、99（待人工退票），這些仍佔唯一槽；23（草稿／處理中）不受唯一保護
- 影響：同一張票在不同畫面、報表、防重複判斷中的計數不同；已訂張數偏高，已取消的單擋住重新訂票，或反過來草稿未被防重複。
- 優化作法：由業務確認「有效票」狀態集合，寫成單一定義（固定的 SQL 片段或計算欄位，例如 `isActive AS CASE ... END PERSISTED`），filtered index 與所有查詢一致使用。根本解是把「票的有效版本」與「歷史版本」分開（需重新設計）。

#### A-03【高】報表表沒有任何唯一鍵

- 問題：九張報表表都只有 identity PK，程式以 `IF NOT EXISTS` 或不加鎖的 `MERGE` 防重複。
- 證據：`RR:32,144,220,328`（不存在才新增）、`RR:893-934,1052-1095,1180-1221,1338-1381`（MERGE 無 HOLDLOCK）；`ReportRefundRepository.cs:60-75`。四張日表的檢查鍵都沒有納入 `extSrcId`。
- 影響：兩個匯入請求同時執行，或排程與手動觸發撞在一起，會寫出重複列，彙總金額加倍。
- 優化作法：依程式實際使用的自然鍵加唯一約束（加之前先清重複）：

| 表 | 建議唯一鍵 |
|---|---|
| ReportDailyBording | (dataSource, extSrcId, boardingDate) |
| ReportDailyTrans | (dataSource, extSrcId, transactionDate)，transactionDate 需先統一只存日期（見 H-05） |
| ReportDetailDailyBording／Trans | (dataSource, extSrcId, 日期, seatUUID, tktNo, transactionType)，需先統一 transactionType 的值 |
| ReportMonth*／ReportQuarter* | (dataSource, extSrcId, 期間起日) |
| ReportManualRefund | (dataSource, tktNo) |

  MERGE 加 `WITH (HOLDLOCK)`；`IF NOT EXISTS` 改為依唯一鍵的 upsert。

#### A-04【高】Ticket 與 Train 無法建立參照關係

- 問題：Train 的 PK 是 (bookOrdrNo, direction, trnNo)，Ticket 沒有 trnNo，只能用 (bookOrdrNo, direction) 關聯；Train 在 (bookOrdrNo, direction) 上又沒有唯一約束。
- 證據：`Train PK(bookOrdrNo, direction, trnNo)`；`ConfirmChangeTicketRepository.cs:64` 以兩欄 JOIN。確認購票時車次可能被改（`BJ:1313`），之後以新車次 UPDATE Train 會影響 0 筆（`BJ:1327`）。
- 影響：同一訂單同方向若出現兩個車次，Ticket JOIN Train 會重複計數；車次變更讓 PK 本身改變，更新靜默失敗。
- 優化作法：確認「一張訂購單一個方向只有一個車次」是否為業務規則；是的話，Train 改以 (bookOrdrNo, direction) 為 PK，trnNo 降為一般欄位，Ticket 建立 FK (bookOrdrNo, direction) → Train。

#### A-05【中】Order 結構無法表達自身規則

- 問題：Order 沒有狀態欄位、沒有 direction 欄位；方向靠 oTrnNo／rTrnNo 哪一欄有值推斷，且兩欄可以同時為 NULL 或同時有值。
- 證據：`Order` 欄位只有 oTrnNo、rTrnNo、payDeadline；`Infrastructure/Repositories/Request/OrderRepository.cs:151` 以欄位是否有值判斷方向。唯一索引 `UX_Order_reqOrdrNo_combo(reqOrdrNo, oTrnNo, rTrnNo)` 含 NULL 欄位。
- 影響：訂單狀態只能從 Train／Ticket 推算；資料錯誤時（兩欄皆空）無從防範。
- 優化作法：短期加 CHECK（oTrnNo、rTrnNo 恰有一個非 NULL）。是否把方向與狀態收斂到 Order，與 A-04 一起決定（需重新設計）。

#### A-06【中】全庫沒有 CHECK 約束

- 問題：列舉值與數量關係完全靠程式保證。
- 證據：`sys.check_constraints` 0 筆。
- 影響：direction 寫入 0 或 3、psgrType 超出 1～5、needCnt 為負、gotCnt 大於 needCnt、金額為負等錯誤資料都能寫入，問題只會在報表或對帳時才發現。
- 優化作法：至少補上：

| 表.欄位 | 條件 |
|---|---|
| *.direction | IN (1, 2) |
| *.psgrType | BETWEEN 1 AND 5 |
| RequestTicketNeed | needCnt > 0、gotCnt BETWEEN 0 AND needCnt |
| Request.status、Ticket.tktSeatStatus、Train.tktOrderStatus | IN（SystemCodes 對應類別的值） |
| 報表 dataSource | IN ('internal', 'tra') |
| 報表 isPriorRefund | IN ('Y', 'N') |
| Ticket 金額欄 | >= 0 |

#### A-07【中】應有的 FK 缺漏

- 問題：多個參照欄位沒有 FK。
- 證據：Request.holidayId → TrhProduct.holidayId、RequestLeg／Train 站碼 → TraStaid、Request.lockedBy → JobRunLog、SftpLog.productRowId／videoRowId、FilesLog.HolidayRowId／VideoRowId 都沒有 FK。FilesLog 的 Entity 把這兩欄宣告成非 nullable `long`（`Domain/Entities/FilesLog.cs:6-7`），應為空時寫成 0。
- 影響：孤兒資料無法偵測；FilesLog 的 0 值看起來像有效關聯。
- 優化作法：清理後補 FK（TraStaid 的 PK 含 languageCode，需先處理 J-04 才能被參照）；FilesLog 的 Entity 改為 nullable，0 值清成 NULL。

#### A-08【中】甲方規格「必定有值」的需求單欄位，DB 允許 NULL 且有缺值資料

- 問題：甲方 API 規格（`台鐵假期_API_261202.01.xlsx` QueryRequestList）把申請人、申請人員編、申請人組別標為必定有值，DB 沒有對應的約束。
- 證據：`Request.applicantNo`、`Request.applicantTeamId` 允許 NULL；申請人姓名以 `applicantNo` LEFT JOIN `opagm20` 取得。本機 DB（603 筆需求單，2026-12-04 查詢）：`applicantNo` 缺值 6 筆、`applicantTeamId` 缺值 17 筆、`applicantNo` 對不到 `opagm20` 7 筆。另有 3 筆狀態 3（已完成）的需求單沒有去程 `RequestLeg`。
- 影響：查詢需求單列表時，這些欄位回空值，與規格的「必定有值」不符。
- 優化作法：清查缺值資料後，`applicantNo`、`applicantTeamId` 改為 `NOT NULL`；建立需求單時檢查申請人存在於 `opagm20`。

### B. 狀態與代碼

#### B-01【高】程式沒有狀態 enum，全是魔術數字

- 問題：狀態值與意義只存在 SystemCodes 表與註解中，程式到處寫死數字。
- 證據：`BJ:147,357,364,375-383`、`RequestRepository.cs:221,246`、`TicketRepository.cs:277`、`RR:1586`（99）、`QueryRequestListRepository.cs:84`（拿字串 '5' 比 int）；只有 `CancelRequestService.cs:25-31` 用私有常數。
- 影響：改一個狀態意義需全文搜尋數字；B-02 這類錯值難以發現。
- 優化作法：以 SystemCodes 為準產生程式端 enum（或反過來由程式 enum 產生 SystemCodes 種子資料），兩者只維護一份；DB 端以 CHECK 限制值域（A-06）。

#### B-02【高】Train.tktOrderStatus 寫入不屬於該代碼類別的值

- 問題：TRH003 取消成功但回應沒帶狀態時，預設寫入 24。24 是 SeatStatus（代售業者購票取消），OrderStatus 中對應的是 26。
- 證據：`BJ:58`（`CancelledTktOrderStatus = 24`）、`BJ:1414,1424`；SystemCodes OrderStatus 的值為 2、5、6、7、8、10、25、26。本機 Train 有 3 列 tktOrderStatus 為 NULL。
- 影響：訂單狀態出現代碼表查不到的值，畫面與報表顯示空白或歸類錯誤。
- 優化作法：修正預設值；Train 與 Ticket 的取消狀態分開定義；加 CHECK 擋住非 OrderStatus 的值；欄位改 NOT NULL。

#### B-03【高】Request.status = 1 同時代表兩種狀態

- 問題：BookingJob 撿單時設 1（處理中，會寫 lockedAt）；InApi 劃位後也設 1（待確認，沒有 lockedAt）。逾時排程把 status = 1 一律改成 5。
- 證據：`RequestRepository.cs:245`、`Application/Services/InApi/CreateTktOrder/CreateTktOrderService.cs:61`、`Infrastructure/Repositories/UpdateOverTimeTicket/UpdateOverTimeTicketRepository.cs:133`。
- 影響：逾時排程可能把正在處理中的需求單直接標成已取消，或反之。
- 優化作法：拆成兩個狀態值（例如新增「待確認」），SystemCodes 同步新增；逾時排程只處理對應狀態。

#### B-04【中】代碼存在但欄位不存在，或欄位存在但代碼表沒有

- 問題：
  - SystemCodes 有 `RequestLegStatus`（1～4），但 RequestLeg 沒有狀態欄位，只有 finishAt（取消時也寫 finishAt，`CancelRequestService.cs:92`）。
  - SeatStatus 99（待人工退票）是本系統自訂值，與台鐵代碼混在同一類別。
  - TransactionErrorLog.status、ReportManualRefund.processStatus（1 核准、2 駁回、3 補件審查中）、報表 transactionType、refdFeePayway 的值只寫在註解或 SQL 字面值。
- 影響：RequestLeg 已完成與已取消無法區分；自訂值與台鐵值撞號的風險。
- 優化作法：RequestLeg 補 status 欄位並與 RequestLegStatus 對應，或刪除無用代碼；自訂狀態用不會和台鐵重疊的區段並標註來源；所有列舉欄位都在 SystemCodes 登記。

#### B-05【中】商品／影片 status 實際用法與註解不符

- 問題：Entity 註解寫 0 暫存、1 草稿、2 審核中、3 退回、4 審核完成，但送審成功時程式設 1。
- 證據：`Domain/Entities/TrhProduct.cs:41`、`Video.cs:41`；`TRH101Service.cs:136`、`TRH103Service.cs:91`；`ProductRepository.cs:100,166`、`TRH102Repository.cs:38`、`TRH104Repository.cs:58` 皆為數字字面值。
- 影響：「1」在註解是草稿、在程式是已送審，後續維護容易誤判。
- 優化作法：依實際流程重新定義值與意義，同步更新 SystemCodes ProductStatus 與 Entity 註解。

#### B-06【低】用 int／字元當布林

- 問題：TrhProduct.isPublish、isFeatured 是 int；TraStaid.common 用 'V'／NULL；報表 isPriorRefund 用 'Y'／'N' 的 nvarchar(1)；opagm20.stfn_sts 是 bit 但 0 代表在職。
- 影響：查詢條件寫法不一，容易寫錯。
- 優化作法：改 bit NOT NULL，欄名表達真值方向（例如 isActive）。

### C. 正規化與冗餘

#### C-01【高】Ticket 一列混放訂位、退票、換票三種資料，換票歷史會被覆蓋

- 問題：Ticket 同時有訂位欄（tktPrice、qrCode…）、退票欄（refd*、refundFee、refundTktPrice、finalPrice、refundedAt）、換票欄（psgrTypeO、tktPriceO、diffTktPrice、changeFee、finalPriceExchange、changedAt）。換票做法是舊列設 6、再新增一列，但舊列 UPDATE 只以 (bookOrdrNo, passengerSeq, direction) 為條件，不帶狀態。
- 證據：`ConfirmChangeTicketRepository.cs:122-127`（WHERE 無狀態條件）、`:186`（新增新票）；本機有 86 組 (bookOrdrNo, direction, passengerSeq) 對應多列。新票不帶 exchangeDeadline，「只能換一次」靠這個 NULL 間接限制。報表以「同訂單第一張被換掉的票」推測原票（`RR:462-468,563-569`）。
- 影響：同一旅客的歷史列（已取消 24、已退 8）會被改成 6，歷史失真；新票與原票沒有直接關聯，報表的原票號會對錯。
- 優化作法：短期：換票 UPDATE 加上「只改目前有效票」的條件，並把 Update 與 Insert 包進同一交易；新票增加欄位記錄原票的 seatDetailId（或 tktNo）。根本解是把退票、換票異動與票本身分開（需重新設計）。

#### C-02【高】RequestTicketNeed.gotCnt 是 Ticket 的冗餘計數，且有兩種更新方式

- 問題：gotCnt 可由 Ticket 計算，但另外存一份；BookingJob 寫絕對值（在 Ticket 交易之外），InApi 用遞增且 JOIN 沒帶 direction。
- 證據：`BJ:304-305`；`Infrastructure/Repositories/InApi/ConfirmTktOrder/ConfirmTktOrderRepository.cs:187-195`（PK 是三欄，JOIN 只用兩欄）。
- 影響：去回程的單，InApi 會把兩個方向一起加；Ticket 寫入成功但 gotCnt 未更新時，排程誤以為還缺票而重訂。
- 優化作法：以 Ticket 即時計算取代 gotCnt；若需保留以利效能，限定只由單一路徑、在同一交易內更新，並修正 direction 條件。

#### C-03【中】Request.tktCnt 與 RequestTicketNeed 的關係不明確

- 問題：tktCnt 是單程張數加總，但去回程時 RequestTicketNeed 每票種有兩列，SUM(needCnt) 為 tktCnt 的兩倍，與 Entity 註解矛盾。預約量查詢以 SUM(tktCnt) 計算，未扣 gotCnt。
- 證據：`CreateRequestService.cs:67`、`Domain/Entities/Request.cs:71`、`QueryBookingTimeAndBookedCountRepository.cs:78`。本機 2 筆 tktCnt 與去程 needCnt 加總不符。
- 影響：預約量統計偏差；兩處不同步時不知道哪個為準。
- 優化作法：明確定義 tktCnt（每方向張數）並以 CHECK 或計算欄位保持一致，或移除 tktCnt 改由 RequestTicketNeed 計算。

#### C-04【中】RequestLeg 車次以重複欄位組儲存

- 問題：trnNo1／triggerCount1、trnNo2／triggerCount2、trnNo3／triggerCount3。
- 證據：查詢需 `CROSS APPLY (VALUES ...)` 攤開（`QueryBookingTimeAndBookedCountRepository.cs:81`）。
- 影響：候補車次上限固定為 3；依車次查詢無法建索引。
- 優化作法：需拆成子表（需重新設計）。現有表範圍內只能在三個 trnNo 欄位各建索引或建計算欄位，效益有限。

#### C-05【中】同一份資料存在多處

- 問題：
  - boardingDate、startStaCode、endStaCode 同時在 RequestLeg 與 Train。
  - 車次同時在 Order.oTrnNo／rTrnNo 與 Train.trnNo。
  - payDeadline 在 Order，refundDeadline／exchangeDeadline 逐張存在 Ticket。
- 證據：本機比對 Train 與 RequestLeg 的日期與站碼目前一致（0 筆不同），但 A-04 所述車次變更時 Order 與 Train 會分歧。
- 影響：更新一處漏改另一處就產生矛盾，且無約束可偵測。
- 優化作法：決定每個屬性的唯一來源（需求面放 RequestLeg、實際訂到的放 Train），其餘改由 JOIN 取得；保留的冗餘欄位需在同一交易內同步更新。

#### C-06【中】報表明細是 Ticket 的快照，transactionDate 意義各表不同

- 問題：internal 明細由 Ticket＋Train＋Order＋Request 複製；DetailBording 的 internal 用 Train 建立日當 transactionDate，tra 用 boardingDate；DetailTrans 用完整時間戳。
- 證據：`RR:426-437,451,491-533,547-549`、`RS:554`。
- 影響：同名欄位語意不同，比對需各自處理；快照不會隨 Ticket 後續異動更新（見 H-02）。快照只留 extOrderNo、traOrderNo 等外部識別碼、沒有回到 Ticket 的一對一參照，反查來源時容易 JOIN 出多列（實例見 H-08）。
- 優化作法：統一 transactionDate 的定義並寫入欄位描述；快照欄位需明確標示「產生時點的值」。

#### C-07【低】已停用欄位仍被寫入

- 問題：Request.estimatedBookingTime 已改由 RequestLeg 管理，但 InApi 仍寫入；FilesLog.Content 一律寫空陣列（檔案改存磁碟），讀取端遇到空內容卻回 NotFound。
- 證據：`CreateTktOrderService.cs:357`；`UploadfileService.cs:157-158`、`ProductService.cs:210,241,710-714`。
- 優化作法：確認無人讀取後移除欄位，或在欄位描述標註停用。

### D. 型別與長度一致性

#### D-01【高】參數長度與欄位長度不一致，造成截斷或寫入失敗

- 問題：Dapper 參數的 Size 與 DB 欄長不一致。參數 Size 小於值時會被靜默截斷；值超過欄長時 SQL 報錯。
- 證據：

| 位置 | 參數 Size | DB 欄長 | 結果 |
|---|---|---|---|
| ApiCallLog.transCode（`GetETicketService.cs:58` 寫入 "Tickets.GetETicket"） | 10 | 10 | 靜默截斷 |
| SftpLog.files | 500 | 1000 | 超過 500 靜默截斷 |
| TrhProduct.pics（`TRH101Repository.cs:214`） | 300 | 300 | 多檔名最後一個被切斷 |
| TrhProduct.pics（`TRH101Repository.cs:377`） | 1000 | 300 | 報錯 |
| Video.prodProd／pic（`TRH103Repository.cs:118,126`） | 50／300 | 12／255 | 報錯 |
| SftpLog.prodProd／prodProdComp／source（`SFTPLogRepository.cs:30-32`） | 50／50／15 | 12／4／10 | 報錯 |
| Request.ordrProd（`RequestRepository.cs:52,150,321`） | 50 | 4 | 報錯 |

- 影響：紀錄內容被截斷而失去追查價值；特定輸入讓寫入整個失敗。
- 優化作法：以 DB 欄長為準統一參數 Size 與 DTO 驗證長度（或改由欄位定義產生）；欄長本身依 D-02 重新決定。

#### D-02【中】同一語意欄位在各表型別與長度不同

| 語意 | 各表定義 |
|---|---|
| psgrType | Ticket、RequestTicketNeed tinyint；ReportDetail* int；ReportManualRefund nvarchar(10)；SystemCodes.codeValue varchar(50)；Ticket Entity int、RequestTicketNeed Entity byte |
| extOrderNo／traOrderNo | Ticket nvarchar(36)／(37)；ReportDetail* nvarchar(50)；ReportManualRefund nvarchar(60)；TransactionErrorLog varchar(36)／(37) |
| 金額 | Ticket int；報表 decimal |
| tktSeatStatus | Ticket int；ReportDetailDailyBording nvarchar(2)（寫入時 CAST 成 nvarchar(10)，`RR:454`） |
| customerId | Ticket nvarchar(10)；ReportManualRefund nvarchar(20) |
| holidayId | Request／TrhProduct／ReportDetail* nvarchar(15)；ReportManualRefund nvarchar(20) |
| 站碼、車次 | 多數 nvarchar(4)；ReportManualRefund nvarchar(10)；train_fare varchar(10) |
| prodProd／ordrProd | Request 50／4；ApiCallLog、TrhProduct 50／50；SftpLog、Video 12／12 |
| 員編 | opagm20.stfn_stfn varchar(20)；Request.applicantNo nvarchar(10)（有索引 `IX_Request_applicantNo_createdAt`）；Request／Order／Ticket／Train.modifiedBy nvarchar(10)；TrhProduct／Video.applicantNo varchar(10)；DTO 驗證 6 碼（`CreateRequestRequest.cs:58`）。bf36f18 交易日明細查詢多一處 `req.applicantNo = op.stfn_stfn` 的 JOIN（`RR:848`）。本機量測（2026-12-07）：聯結多筆時 nvarchar 對 varchar 會整張掃描 opagm20（新版 QueryRequestList 因此以 `CAST(... AS varchar(20))` 聯結）；只聯結一筆時兩種寫法都是 2 頁邏輯讀取。Request.applicantNo 本機最長 6 碼、全為英數，轉成 varchar 不會失真；改型別須先刪除再重建上述索引，舊程式以 nvarchar 參數查 applicantNo 的 SQL 需逐支量測 |
| 組別 | opagm20.stfn_team char(2)；Request.applicantTeamId、TrhProduct.appliedTeamId nvarchar(10)。`CreateTktOrderService.cs:32` 以請求的 applicantTeamId 與 stfn_team 比對 |
| boardingDate | 多數 date；ReportManualRefund datetime |
| 計數 | Month／Quarter Bording 的 totalPriorRefundCnt 為 decimal，其他計數為 int |

- 影響：JOIN 時隱含轉型、索引失效；資料在表之間搬移時截斷或格式不一；SystemCodes 與數字欄位 JOIN 時，遇到非數字代碼（如 TRHErrorCode 'O00004'、codeValue '-1'）可能轉型失敗（`ConfirmChangeTicketRepository.cs:65`、`RR:1584`）。
- 優化作法：為每個業務語意訂一個標準型別（例如單號 varchar(n)、站碼 char(4)、psgrType tinyint、金額 int 或 decimal 二擇一、日期 date），全庫一致；變更時同步 Entity、DTO 驗證與參數宣告。

#### D-03【中】varchar 與 nvarchar 混用，Dapper 預設 nvarchar 參數造成隱含轉換

- 問題：TransactionErrorLog、JobRunLog、ScheduledJobState、SystemCodes、opagm20、train_fare 的鍵欄位為 varchar，但程式參數為 `DbType.String` 或未指定型別（預設 nvarchar(4000)）。
- 證據：`ValidStfn_stfnRepository.cs:33-34`、`GetCodeListRepository.cs:35,40`。
- 影響：欄位端 CONVERT_IMPLICIT，估計值與 CPU 成本變差；若正式區是 SQL_* 定序會退化為掃描（正式區定序未確認）。
- 優化作法：統一字串欄位為 nvarchar 或 varchar 之一（純英數代碼可用 varchar，參數指定 `DbType.AnsiString`）。

#### D-04【中】varchar 欄位存中文

- 問題：TransactionErrorLog.errorMessage、lastReplayResult、resolvedNote 是 varchar，內容是中文例外訊息與備註。
- 影響：CP950 以外的字變成「?」，錯誤紀錄失真。
- 優化作法：改 nvarchar。

#### D-05【中】Entity 型別與 DB 不一致

- 問題：Ticket.psgrType（DB tinyint／Entity int）；ReportDetailDailyBording.transactionDate（DB NULL／Entity 非 nullable DateTime，internal 實際寫 NULL `RR:611`）；Month／Quarter Entity 的 boardingMonth 沒有對應欄位；月報、季報查詢把不同表的資料讀進另一張表的 Entity（`RR:1667-1701,1733-1762`），欄位不同的部分靜默變 null；productRowId 是 bigint，參數有 Int32 與 String(15) 兩種（`ProductRepository.cs:71,113`、`TRH101Repository.cs:140`）。bf36f18 的 `ReportDetailDailyTrans` Entity 新增 `bookOrdrNo`、`applicant`、`applicantNo`，DB 表沒有這三欄（本機確認），值來自交易日明細查詢的 JOIN（`Domain/Entities/ReportDetailDailyTrans.cs:39-42,181-189`、`RR:839-866`）；INSERT 用明確欄位清單不含這三欄（`RR:216-311`），不會寫壞，但同一個 Entity 同時當表結構與讀取模型。
- 影響：讀取時例外或靜默遺失欄位；Entity 看不出哪些欄位真的在表上。
- 優化作法：Entity 由實際結構對照修正；查詢結果使用專屬的讀取模型，不借用其他表的 Entity。

#### D-06【低】價格與多值資料存成文字

- 問題：TrhProduct.price／priceEnUs 是 nvarchar(1000) 的說明文字；pics 是逗號分隔的多檔名（nvarchar(300)）；SftpLog.files 是多檔名字串；人工退票附件以分號串接後當成單一檔名上傳。
- 影響：無法查詢或驗證；長度上限造成截斷（D-01）；附件串接導致上傳失敗（CODE_REVIEW_ISSUES 已記錄）。
- 優化作法：price 欄位改名明確表示為「價格說明」；多值欄位的根本解是子表（需重新設計），短期至少統一分隔符並在寫入時檢查長度。

### E. 單號與鍵

#### E-01【中】單號產生規則有兩份，DB 預設值從未使用

- 問題：Request.reqOrdrNo、Order.bookOrdrNo 的 DEFAULT 用 sequence 組單號，但程式另外用 FORMAT 自行組好再寫入。
- 證據：`RequestRepository.cs:97`、`OrderRepository.cs:35`（OPTIMIZATION_BACKLOG OPT-003）。
- 影響：兩份規則可能不一致（程式版曾有 VARCHAR(5) 溢位問題，已於 `bea7ded` 修正）。
- 優化作法：只保留 DB 預設值，INSERT 以 `OUTPUT INSERTED.*` 取回單號。

#### E-02【中】單號長度剛好塞滿欄位，沒有擴充空間

- 問題：'REQ-' + 8 碼日期 + '-' + 5 碼 = 18，'BK-' + … = 17，欄位長度恰好相等；sequence 全域遞增不按日重置，超過 99,999 後 `RIGHT(..., 5)` 截掉高位，單號不再遞增。
- 證據：sequence 本機目前值約 809、928；欄位 nvarchar(18)／(17)。正式區的 `seq_Order` 曾被手動改成 CYCLE（OPT-007），各環境設定不一致。
- 影響：短期不會撞號，但單號排序與實際順序不符；sequence 設定各環境不同。
- 優化作法：sequence 設定納入版本化 DDL；如需每日流水號，由業務決定是否改規則。外部參照的長度欄位（Ticket.bookOrdrNo 等）一併檢查。

#### E-03【低】部分 PK 與約束名稱由系統自動產生

- 問題：TrhProduct、TrhProductDesc、Video 的 PK（`PK__TrhProdu__...`）、TransactionErrorLog 的預設值約束（`DF__Transacti__...`）。
- 影響：各環境名稱不同，遷移腳本無法用固定名稱操作。
- 優化作法：重新命名為固定名稱。

### F. 並行控制欄位

#### F-01【高】Request 鎖欄位缺少持有者檢查

- 問題：撿單（TryClaim）是條件式 UPDATE，本身安全；但鎖逾時只有 5 分鐘，逾時會被下一輪回收，而寫回結果（MarkResult）的 WHERE 只有 reqOrdrNo，不檢查 lockedBy。
- 證據：`RequestRepository.cs:196,243-246,278`；`BJ:32`（5 分鐘）、`BJ:101`（AllowConcurrent = true）；`SchedulerRunner.cs:35`（每輪先回收）。
- 影響：同一張需求單被兩輪排程同時處理，結果互相覆蓋，可能重複訂票。
- 優化作法：寫回時加 `AND lockedBy = @jobRunId`，影響 0 筆視為鎖已失效；鎖期限需長於單筆最長處理時間，或處理中續鎖（OPT-012）。

#### F-02【高】讀出狀態後在程式判斷、再整列寫回

- 問題：取消、退票先以 NOLOCK 讀出狀態，在 C# 判斷，再以 PK 整列 UPDATE，UPDATE 不帶狀態條件。
- 證據：`CancelRequestService.cs:58,80,108`；`ConfirmRefundTicketService.cs:61`、`ConfirmRefundTicketRepository.cs:85-86`。
- 影響：與排程或另一個請求同時操作時，已處理的單被覆寫，或同一張票重複退票。
- 優化作法：一律改為「條件式更新」：`UPDATE ... WHERE pk = @pk AND status = @expected`，以影響列數判斷是否成功；需要時加 rowversion 欄位做樂觀鎖。

#### F-03【中】整列覆寫把未設定的欄位改成預設值

- 問題：DapperSqlBuilder 的 ignoreNullValues 只跳過 null，非 null 的預設值（空字串、0、false）會被寫回。
- 證據：`TRH002Service.cs:86-92` 以 `new RequestEntity { reqOrdrNo, status }` 呼叫 UpdateAsync，creatorIp、holidayId、tktCnt、needReturn 被覆寫；同機制也讓 UPDATE 無法把欄位設回 NULL（`DapperSqlBuilder.cs:37-79`）。
- 影響：需求單主資料被清空。
- 優化作法：更新只列出要改的欄位，不使用整列 Entity 更新。

#### F-04【中】ScheduledJobState 鎖沒有持有者

- 問題：取鎖是原子 UPDATE（安全），但釋放只用 `WHERE jobType`；逾時 30 分鐘寫死；取鎖後寫 JobRunLog 失敗時不會釋放；lastResult 永遠是 NULL。
- 證據：`ScheduledJobStateRepository.cs:22,27-38,48-51`；`SchedulerRunner.cs:44,65-67`。
- 影響：執行超過 30 分鐘時，舊執行的 finally 會釋放新執行的鎖；狀態欄位沒有參考價值。
- 優化作法：增加持有者欄位（或沿用 lockedBy 概念記 jobRunId），釋放時比對；逾時設定化；lastResult 寫入修正。

### G. 索引

#### G-01【高】Ticket 主要查詢欄位沒有一般索引

- 問題：Ticket 只有 PK 與三個 filtered unique index。bookOrdrNo（FK 欄位）、extOrderNo、traOrderNo、tktNo、seatUUID、tktSeatStatus 都沒有一般索引；查詢不帶與 filter 相同的條件時，filtered index 不會被使用。
- 證據：`OrderRepository.cs:117,133`、`TicketRepository.cs:161,193,245`、`ConfirmRefundTicketRepository.cs:93`（依 tktNo）、`UpdateOverTimeTicketRepository.cs:117` 與 `ConfirmTktOrderRepository.cs:41`（tktSeatStatus = 23）、`RR:845`（交易日明細以 extOrderNo＋traOrderNo JOIN Ticket，不帶 filter 條件，filtered unique index 用不到，見 H-08）。
- 影響：Ticket 是成長最快的業務表，所有查詢與 FK 檢查都是全表掃描；刪除 Order 時 FK 檢查也要掃描。
- 優化作法：建立 (bookOrdrNo, direction)、(tktNo)、(traOrderNo)、(extOrderNo)、(tktSeatStatus) INCLUDE 常用欄位的索引；建索引前以實際查詢計畫確認。

#### G-02【中】Request、Train、RequestLeg 缺查詢索引

- 證據與建議：

| 表 | 查詢 | 位置 | 建議索引 |
|---|---|---|---|
| Request | status IN (0,2,6) 撿單 | `RequestRepository.cs:218-228` | (status) INCLUDE (holidayId) |
| Request | createdAt DESC 分頁 | `QueryRequestListRepository.cs:147,156` | (createdAt) |
| Request | lockedAt 回收 | `RequestRepository.cs:197` | (status, lockedAt) |
| Train | boardingDate + trnNo IN | `QueryBookingTimeAndBookedCountRepository.cs:43-44` | (boardingDate, trnNo) |
| RequestLeg | boardingDate + finishAt | 同檔 `:82-84` | (boardingDate) INCLUDE (finishAt) |

  撿單的 `ORDER BY NEWID()` 會強制全部候選列排序，建議改為依 createdAt 或 estimatedBookingTime 排序。

#### G-03【中】查詢寫法使索引無法使用

- 問題：
  - `OrdersRepository.cs:113-240` 把條件包在 `CASE WHEN ISNULL(@p, ' ') ...` 與衍生表內，並以 `FORMAT(createdAt)` 字串排序（`:45,268`）。
  - `@TraType` 宣告 Int32 比對 nvarchar(2) 的 trnClass（`:190,194`）。
  - 報表比對在 WHERE 與 JOIN 用 `CAST(transactionDate AS date)`（`ReportCompareRepository.cs:70-72,132-134,202-205,264-267`）。
- 影響：即使補了索引也用不到。
- 優化作法：條件改為 `(@p IS NULL OR col = @p)` 搭配 `OPTION (RECOMPILE)` 或動態組條件；日期改為半開區間 `col >= @start AND col < @end`；參數型別與欄位一致。

#### G-04【中】報表表缺複合索引，明細表完全沒有索引

- 問題：日／月／季查詢都是「dataSource 等值＋日期範圍＋依日期排序」，現有只有 (dataSource, extSrcId) 與日期單欄索引；兩張明細表除 PK 外沒有索引，但每匯入一列就執行一次 `IF NOT EXISTS (dataSource, 日期, seatUUID)`。
- 證據：`RR:792-803,818-828,843-858,1465-1467,1508-1511`；`ReportRefundRepository.cs:35-46,63,121,142`（tktNo、requestAt、refundTime 無索引）。
- 影響：匯入 N 列就是 N 次全表掃描；明細表隨時間線性變慢。
- 優化作法：A-03 的唯一鍵同時作為查詢索引（日期放在 dataSource 之後）；ReportManualRefund 補 (tktNo)。

#### G-05【中】無用或不匹配的索引

- 問題：ApiCallLog 的索引與查詢不匹配。bf36f18 新增兩支 Dashboard 統計查詢 `WHERE transCode LIKE 'TRH%' AND requestAt >= … AND requestAt < …`，並 `SUM(CASE WHEN apiSuccess …)`，由匿名的 `/api/Watch/TrhThrottle/*` 端點呼叫，查詢區間最長 30 天。現有 IX(transCode, requestAt) 可對 `LIKE 'TRH%'` 做範圍搜尋，不再是無人使用；程式註解提到測試區另建的 `IX_ApiCallLog_RequestAt (requestAt) INCLUDE (transCode)`（本機沒有，見 L-01）也不含 apiSuccess。兩個索引都不涵蓋新查詢，仍需逐列回表讀 apiSuccess。TransactionErrorLog 的 bookOrdrNo、traOrderNo 索引無人使用，而分頁查詢 `WHERE status ORDER BY occurredAt DESC` 卻沒有複合索引；JobRunLog 每輪執行 `WHERE runStatus = 'Running' AND startAt < ...` 但無索引；SftpLog 以 files、FilesLog 以 Filename、Video 以 videoId 查詢都沒有索引；train_fare 只用 destination_code 的查詢無法利用 (origin, destination) 索引。
- 證據：`Infrastructure/Repositories/Logging/ApiCallLogRepository.cs:87-131`、`Controllers/WatchDog/WatchServiceStatusController.cs:256-271,283-298,362-391`；本機 ApiCallLog 只有 PK 與 `IX_ApiCallLog_transCode(transCode, requestAt)`；`TransactionErrorLogRepository.cs:71-83`、`JobRunLogRepository.cs:94-97`、`SFTPLogRepository.cs:67-68`、`FilesLogRepository.cs:85,120`、`TRH104Repository.cs:44`、`GetAvailableStationsRepository.cs:30-52`。
- 優化作法：ApiCallLog 只留一個 `(requestAt) INCLUDE (transCode, apiSuccess)`，同時涵蓋兩支統計查詢，並評估刪除 `(transCode, requestAt)`；其他表移除無用索引，依實際查詢補上：TransactionErrorLog (status, occurredAt DESC)、JobRunLog (runStatus, startAt)、FilesLog (Filename)、Video (videoId)、train_fare (destination_code)。

#### G-06【低】TrhProduct 計數把資料全部撈回程式

- 證據：`ProductRepository.cs:120-147`。
- 優化作法：改 `SELECT COUNT(*)`；排程條件 (apiSuccess, status) 視資料量決定是否建索引。

### H. 報表表

#### H-01【高】日、月、季三份彙總各自從原始資料計算，公式不同且交叉讀取

- 問題：月／季表不是由日表彙總，而是各自從 Train／Ticket 重新計算；而月 CSV 讀日表、季 CSV 讀月表、查詢 API 的月報讀日表、季報讀月表，Quarter 兩張表只有檢查功能會讀。
- 證據：`RR:922-928,1010-1048,1209-1215`；`RS:807-808,892-893`；`RR:985,1272,1451,1674,1694,1738,1755`。退票金額共有三種公式：日 Trans 的 totalRefundTktPrice 只加總 refundTktPrice（`RR:737-738`）；月 Trans、季 Trans 為 refundTktPrice＋finalPriceExchange＋（狀態 6 的 tktPrice）＋（狀態 8 的 finalPrice）（`RR:1074-1079,1360-1365`）；日、月、季 Bording 為 refundFee＋changeFee＋（狀態 6 的 tktPrice）＋（狀態 8 的 finalPrice）（`RR:617-623,913-917,1200-1204`）。
- 影響：同一指標在日、月、季三處數值不同，財務對帳對不上；表內存的值與 API 回傳的值也不同。
- 優化作法：每個指標只保留一個公式；月／季以日表（或明細）彙總，不再各自從 Ticket 計算；若月／季表沒有讀取者，評估改為查詢時即時彙總並停用該表。

#### H-02【高】重跑機制使資料停在舊版本

- 問題：匯入時先刪除 applyIdNo、applyIdAt 皆為 NULL 的資料再重建，但刪除用帶時分秒的起日（`DateTime.Now.AddDays(-6)`），重建用 `.Date`，起日當天不會被刪、又被 NOT EXISTS 擋住重建。internal 明細的 NOT EXISTS 以「整天＋transactionType」判斷（DetailBording 的 transactionType 固定是空字串），只要當天有一筆就整批跳過。刪除、匯入、重建不在同一交易。
- 證據：`RS:457,486,735,965`；`RR:432,476,573-578,1483-1494`。
- 影響：Ticket 後續異動不會反映到報表；中途失敗時已刪資料不會還原。
- 優化作法：日期一律用半開區間的日期值；以唯一鍵做 upsert 取代「刪除＋不存在才新增」；整批在同一交易內完成。

#### H-03【高】核准保護欄位沒有任何程式寫入

- 問題：applyIdNo／applyIdAt 是「已核准就不刪」的依據，但全程式沒有寫入點，INSERT 一律填 NULL。
- 證據：`RR:470,582,624`；全專案 grep 無寫入。
- 影響：保護機制只能靠人工在 DB 直接改值；不改則已交付的報表每次重跑都可能變動。
- 優化作法：確認核准流程是否存在；存在則補上寫入點並在刪除／更新時一律排除已核准列，不存在則移除欄位與相關條件。

#### H-04【中】月／季表欄位集合不一致，含錯誤更新

- 問題：ReportMonthBording 沒有 totalManualRefundAmount、ReportQuarterBording 沒有 totalPrepaidAmount 等，各表欄位集合不同；totalActualRefundAmount、totalAccruedTktPrice 寫入 0、查詢時再用 SQL 算（`RR:929-930,1671-1672,1691-1692`）；`InsertReportQuarterTransDataAsync` 的最後一段 UPDATE 改的是 ReportMonthTrans 而不是季表（`RR:1428-1437`）。季起日寫死特例（2026 Q4 起日 11/01，`RS:864-867`）。
- 影響：表內欄位不可信；季資料覆寫到月表。
- 優化作法：同一粒度的 Bording／Trans 欄位集合對齊；衍生欄位不存、或寫入時就算好，只保留一種；修正錯表更新；期間起日規則改為設定值。

#### H-05【中】欄位語意以字面值與中文字串表達

- 問題：dataSource 'internal'／'tra' 寫死在 SQL；extSrcId 寫死 N'lionTravel'，另有設定值 `ReportSettings.ExtSrcId`（`Common/ReportSettings.cs:14`）；transactionType 用中文字串 '購票'、'換票後新票'、'換票原票'、'退票'，DetailBording 的 internal 填空字串；ReportDailyTrans.transactionDate 是 datetime，日表卻以「日」為單位。
- 證據：`RR:450,455,556-559,571,799`。
- 影響：改名或多業者時需改 SQL；中文字串無法約束、易打錯。
- 優化作法：列舉值改用代碼並登記到 SystemCodes（B-04），加 CHECK；日表日期欄改 date。

#### H-06【中】ReportManualRefund 的更新不分資料來源

- 問題：台鐵回覆時 `UPDATE ... WHERE tktNo = @tktNo`，不帶 dataSource，tra 的回覆覆寫 internal 那一列，dataSource 仍為 'internal'；`GetManualRefundAsync` 的 dataSource 參數只用來選日期欄位，沒有過濾資料來源。
- 證據：`ReportRefundRepository.cs:32-49,110-121`。
- 影響：無法區分我方申請內容與台鐵核定內容。
- 優化作法：確認這張表是「一筆申請一列、含台鐵回覆」還是「每個來源一列」，依此決定唯一鍵與更新條件；欄位命名區分申請值與核定值。

#### H-07【低】匯入解析失敗時寫入假值

- 問題：台鐵 CSV 欄位解析失敗時，boardingDate、recTime 帶 `DateTime.Now`，其他日期帶 `DateTime.MinValue.AddDays(1)`，psgrType、tktPrice 帶 0。
- 證據：`RS:526,537,639`。
- 影響：髒資料以合法值進表，事後難以辨識。
- 優化作法：欄位允許 NULL 的就寫 NULL，不允許的整列拒絕並記錄；配合 A-06 的 CHECK 擋下 0。

#### H-08【高】交易日報表明細查詢 JOIN Ticket 使列數與金額倍增（2026-12-03 新增）

- 問題：bf36f18 的 `QueryDailySettlementDetailAsync` 從 `SELECT *` 改成以 `extOrderNo`＋`traOrderNo` LEFT JOIN Ticket，再 JOIN Order、Request、opagm20 取 bookOrdrNo 與申請人。同一批劃位最多 9 張票共用同一組 (extOrderNo, traOrderNo)，明細表與 Ticket 之間沒有一對一的鍵，明細每一列會對到該批的所有票。
- 證據：`RR:845`（JOIN 條件）、`RR:839-866`；`RS:119-124` 沒有去重，`rowCount` 一併膨脹。本機實測：
  - 明細全表 3,659 列，JOIN 後 21,582 列。
  - 2026-10-01～12-31、dataSource = internal：1,801 列 → 12,962 列。
  - 單一明細列最多對到 13 張票；Ticket 有 821 組 (extOrderNo, traOrderNo) 對應多列。
- 影響：交易日明細的筆數與金額加總倍增，提供給財務的報表數字錯誤。這是 C-06「快照表與來源表沒有參照」的直接後果。
- 優化作法：JOIN 改用明細本身可一對一對應 Ticket 的鍵（明細有 seatUUID、tktNo），或先以 (extOrderNo, traOrderNo) 取 DISTINCT 的 bookOrdrNo 再 JOIN；修完以全表列數不變驗證。改動只有一段 SQL 條件，建議不等階段 6，先行修正（見第 3 節）。

### I. Log 與個資

#### I-01【高】ApiCallLog 同時存明文與密文，含旅客個資與票券資料

- 問題：requestJson 存送出前的明文，responseJson 在成功時存解密後明文，同一列又存 encryptedBody、encryptedKey、requestIv、tag、encryptResponse。
- 證據：`ApiClientHelper.cs:75,114-117,136-137,230`。
- 影響：能讀這張表的人不需解密就取得旅客證號、票號、QR Code；加密欄位沒有保護效果，只增加體積（5 個 nvarchar(max)）。
- 優化作法：明文欄位遮罩敏感欄位或不存；密文與金鑰不需同時保存；欄位層級可用 Always Encrypted 或改存摘要。紀錄表本身的重新設計見 OPTIMIZATION_BACKLOG OPT-014（需重新設計）。

#### I-02【中】Log 表沒有保存期限

- 問題：ApiCallLog、JobRunLog、TransactionErrorLog、SftpLog、DataProtectionKeys 全程式沒有刪除或封存。bf36f18 新增的 `TrhThrottleMetricsHistory` 有 30 天清除（每小時第 0 分執行 DELETE），是全庫第一個有清除機制的紀錄類表；上列各表仍沒有。
- 證據：`Application/HostedServices/TrhThrottleMonitorHostedService.cs:22,159-161`、`Infrastructure/Repositories/Throttling/TrhThrottleMetricsHistoryRepository.cs:61-69`。
- 影響：表無限成長，含個資的紀錄永久保存。
- 優化作法：訂定各表保存期限，以排程分批刪除或封存；保存期限依個資法與稽核需求決定。`TrhThrottleMetricsHistory` 的清除方式可作為其他 Log 表的範本，但需配合時間欄位的索引（該表的 `recordedAt`、ApiCallLog 的 `requestAt`），否則每次清除都是全表掃描。

#### I-03【中】TransactionErrorLog.payloadJson 保存整筆交易的參數值

- 問題：交易失敗時把交易內所有 SQL 參數序列化存入。
- 證據：`TransactionExecutor.cs:98-105`；讀取用 `SELECT *` 加 NOLOCK（`TransactionErrorLogRepository.cs:61,83`）。
- 影響：業務資料（含旅客資料）以明文留在錯誤紀錄；列表查詢連大欄位一起讀。
- 優化作法：遮罩敏感參數；列表只讀需要的欄位。

#### I-04【中】測試用 Job 寫入正式 Log 表

- 證據：`TestEDI_VisibleJob.cs:27-38`（寫入 ApiCallLog 且未 await）。
- 優化作法：移除或改寫獨立紀錄。

### J. 商品與主檔

#### J-01【中】TrhProduct／Video 重複同一組審核欄位，且語意不同

- 問題：兩表都有 status、apiSuccess、errorMessage、applicantNo、modifiedNo、submitedAt、appliedAt、rejectReason，以及 source、prodProd… 一組；商品的 appliedAt 在狀態 3 或 4 寫入、submitedAt 只存日期，影片的 submitedAt 在狀態 2 寫入、appliedAt 在 4 寫入。apiSuccess 與 status 混合使用（複製商品寫 apiSuccess = 1、status = 0，送審排程條件為 apiSuccess = 0 AND status = 0）。
- 證據：`TRH102Repository.cs:38-41`、`TRH104Repository.cs:35-41`、`TRH101Service.cs:138`、`ProductRepository.cs:156`、`TRH101Repository.cs:126,132`。
- 影響：同名欄位兩表語意不同；狀態由兩個欄位組合決定，容易漏判。
- 優化作法：統一兩表審核欄位的寫入時點與意義；apiSuccess 併入 status 的狀態定義。根本解是將審核紀錄抽出（需重新設計）。

#### J-02【中】Video.videoId 沒有唯一約束

- 問題：程式以 `TOP 1 ... ORDER BY videoRowId DESC` 查詢，預期可能重複；UpdateVideoStatus 一次更新所有同 videoId 的列。
- 證據：`TRH103Repository.cs:71-73`、`TRH104Repository.cs:44`。
- 優化作法：確認 videoId 是否應唯一；是則加 filtered unique（同 TrhProduct.holidayId 作法）。

#### J-03【中】train_fare 沒有可用的自然鍵，程式取資料的方式不確定

- 問題：同一組起訖有多筆（本機 36,918 組起訖有兩筆以上，其中 36,878 組全票價不同），以 (起站, 迄站, via_line, direction) 才唯一；程式不使用 via_line、direction，票價查詢取 distance_km 最小的那筆，距離相同時取哪筆不確定。*_97 欄位是柴聯自強號平日票價，以重複欄位組表達；沒有生效日期；`holiday_pkg_weekend_97` 被讀出但未使用；半票分支兩個條件都回傳 fare_half。
- 證據：`GetStationsRepository.cs:37-55`、`GetStationsService.cs:28-46,63-68`、`GetAvailableStationsRepository.cs:41,51`。
- 影響：票價可能取錯路線；票價調整需改程式；無法保留歷史票價。
- 優化作法：加唯一約束 (origin_code, destination_code, via_line, direction)；由業務確認選路規則並寫進查詢；票價版本、車種折扣的結構化需重新設計。資料來源與匯入方式待確認（STRANGLER_PLAN Q6）。

#### J-04【中】多語設計：languageCode 放進 PK

- 問題：SystemCodes PK (codeType, codeValue, languageCode)、TraStaid PK (staid, languageCode)。代碼本身（排序、啟用）與顯示名稱混在同一列，每種語言重複一次。目前只有 TrainClass 與 TraStaid 有 en_US。
- 證據：`RR:1579` JOIN SystemCodes 未帶 languageCode，補上英文資料後報表列數會翻倍；`GetCodeListRepository.cs:29-42` 沒過濾 isActive、排序用 `try_cast(codeValue as int)` 而非 sortOrder；`ConfirmChangeTicketRepository.cs:65,93` 寫死 zh_TW；`TRH105Repository.cs:27-73` 兩語系各寫一段。TrhProduct／Video／TrhProductDesc 則用 theme／themeEnUs 這種「每語言一欄」的另一種做法。
- 影響：其他表無法以 FK 參照站碼或代碼；兩種多語做法並存；新增語系需改表或改程式。
- 優化作法：短期所有 JOIN 一律帶 languageCode、查詢使用 sortOrder 與 isActive。代碼主檔與翻譯分離需重新設計。

#### J-05【中】opagm20 來源不明，型別與其他表不一致

- 問題：程式只讀不寫，推定由外部系統同步，但看不到同步機制；stfn_stfn varchar(20) 與 applicantNo nvarchar(10)／varchar(10) JOIN；欄名無語意（stfn_sts、stfn_job1…）。
- 證據：`ValidStfn_stfnRepository.cs:28-31`、`QueryRequestListRepository.cs:29-33`、`QueryRequestDetailsRepository.cs:47`、`OrdersRepository.cs:61`、`RR:848`（bf36f18 交易日明細查詢新增的 `req.applicantNo = op.stfn_stfn`）。
- 影響：資料過期時驗證錯誤；JOIN 隱含轉換。
- 優化作法：確認來源與同步頻率；員編欄位長度型別全庫一致（D-02）。

#### J-06【低】TrhProductDesc 使用保留字 desc 當欄名

- 證據：`TRH101Repository.cs:334` 需加中括號。
- 優化作法：改名（例如 description）。

#### J-07【低】DataProtectionKeys 金鑰未加密、無清除

- 證據：`Infrastructure/DataProtection/DbXmlRepository.cs:25`；CODE_REVIEW_ISSUES L-21。
- 優化作法：設定金鑰加密（ProtectKeysWith...）；過期金鑰定期清除。

### K. 時間

#### K-01【中】DB 時鐘與程式時鐘混用

- 問題：DB 預設與部分 SQL 用 `GETDATE()`，程式 169 處用 `DateTime.Now`，商品相關用 `DateTime.UtcNow.AddHours(8)`；同一流程混用（撿單用 GETDATE、處理用 Now；lockedAt 用 GETDATE、finishAt 用 Now）。bf36f18 再多一種：新表 `TrhThrottleMetricsHistory.recordedAt` 存 UTC（`DateTime.UtcNow`），是全庫第一個存 UTC 的欄位，與其他表的本地時間並存；ApiCallLog.requestAt 仍存主機本地時間，限流 Dashboard 以 `TimeZoneInfo.Local` 互轉後依分鐘對齊。時區只寫在 entity 註解，欄位本身看不出。repo 全體的 `DateTime.Now` 出現處由 175 增為 182。
- 證據：`RequestRepository.cs:226`、`BJ:198,224`；`Application/HostedServices/TrhThrottleMonitorHostedService.cs:143`、`Infrastructure/HttpClients/Core/ApiClientHelper.cs:77`、`Controllers/WatchDog/WatchServiceStatusController.cs:283-298`、`Domain/Entities/TrhThrottleMetricsHistory.cs:14`。
- 影響：主機與 DB 時間或時區不一致時，鎖逾時、可訂窗口、退換票期限判斷失準（CODE_REVIEW_ISSUES 已記錄 8 小時偏差情境）。
- 優化作法：決定單一時間來源（建議 DB 端或程式端擇一）與時區（台灣時間或 UTC），所有時間欄位描述標明時區。

#### K-02【中】全庫使用 datetime

- 問題：datetime 精度 3.33ms、範圍下限 1753 年；程式以 `DateTime.MinValue.AddDays(1)` 當預設值時會溢位（CODE_REVIEW_ISSUES 已記錄 0001 年刪除失敗）。日期語意的欄位（ReportDailyTrans.transactionDate、ReportManualRefund.boardingDate、submitedAt 只存日期）卻用 datetime。
- 優化作法：新欄位與重構時改 datetime2(0～3)；只存日期的改 date。bf36f18 新增的 `TrhThrottleMetricsHistory` 沒有 DDL，`recordedAt` 的型別在 repo 中沒有定義（L-01），補建表腳本時可直接採用 datetime2。

### L. 命名與結構管理

#### L-01【中】DDL 不在版本控制內，各環境結構不一致

- 問題：repo 沒有建表腳本；sequence 由本機腳本補建（dump 不含）；正式區 sequence 曾手動調整；程式 27 處寫死 `[Centctrl].[dbo]` 資料庫名稱。bf36f18 新增兩個案例，程式已依賴只存在於特定環境的結構：
  - `TrhThrottleMetricsHistory`：repo 只有 entity 與 repository，沒有建表 SQL。本機這張表是工作區 `db/patches/20261201_TrhThrottleMetricsHistory.sql` 依 entity 補建。
  - `IX_ApiCallLog_RequestAt (requestAt) INCLUDE (transCode)`：只在程式註解寫測試區已請 DBA 建立，repo 沒有腳本，本機 DB 也沒有（ApiCallLog 只有 PK 與 `IX_ApiCallLog_transCode`）。程式以 try/catch 降級處理索引不存在的情況。新查詢另外要讀 apiSuccess，此索引與現有索引都不涵蓋（G-05）。
- 證據：`Domain/Entities/TrhThrottleMetricsHistory.cs:1-62`、`Infrastructure/Repositories/Throttling/TrhThrottleMetricsHistoryRepository.cs:15-79`；`Infrastructure/Repositories/Logging/ApiCallLogRepository.cs:93-95`、`Application/Interfaces/Repositories/Logging/IApiCallLogRepository.cs:38-42`；本機 `sys.indexes`。
- 影響：重構時無法確認各環境起點；資料庫改名或拆庫時需改程式；新功能部署到沒有對應物件的環境時，寫入失敗或查詢退化。
- 優化作法：見 OPTIMIZATION_BACKLOG OPT-007（先建立 baseline 再進行任何結構變更）；SQL 移除資料庫名稱前綴。baseline 要涵蓋 `TrhThrottleMetricsHistory` 與 ApiCallLog 的新索引；之後新增的表與索引一律隨程式附腳本。這是本文件所有優化作法的前置條件。

#### L-02【中】隔離層級與 NOLOCK

- 問題：READ_COMMITTED_SNAPSHOT 關閉（本機），程式以大量 `WITH (NOLOCK)` 避免阻塞，包括撿單與狀態檢查。bf36f18 新表的查詢也沿用 NOLOCK（`TrhThrottleMetricsHistoryRepository.cs:59`）。
- 影響：NOLOCK 可能讀到未提交或重複的資料，用於狀態判斷時更危險（F-02）。
- 優化作法：確認正式區設定；評估開啟 RCSI 後移除 NOLOCK。

#### L-03【低】命名慣例混用

| 類型 | 例子 |
|---|---|
| 大小寫風格 | 多數 camelCase；FilesLog 全 PascalCase；ReportManualRefund 的 PK 大寫開頭；train_fare、opagm20 用 snake_case |
| 拼字 | 表名 Bording（應為 Boarding，程式也全拼錯，但 DTO 與 API 拼對）；submitedAt；`IReportChechRepository.cs` |
| 同義異名 | modifiedBy（Request、Order…）vs modifiedNo（TrhProduct、Video）；ordr／order 混用（reqOrdrNo、extOrderNo） |
| 縮寫無語意 | opagm20、stfn_*、psgrTypeO、refdReason |

- 優化作法：訂命名規範，於重構時統一；表名修正需配合程式一次切換（可先建同名 synonym 過渡）。

#### L-04【低】欄位描述存在但未與程式同步

- 問題：DB 有 232 筆欄位描述（extended properties），但本次發現的多處語意（狀態值、transactionDate 定義、時區）與描述或註解不符。
- 優化作法：重構時以程式實際行為更新描述，並納入版本化 DDL。

#### L-05【低】未使用的程式與殘檔

- 問題：`Infrastructure/Repositories/ApiCallLog/ApiCallLogRepository.cs` 為 0 byte；DbSource 的 MRP 未使用；`QueryExportMonth/QuarterBordingAsync`、`GetTicketStatusName` 無呼叫者。
- 優化作法：移除，減少盤點與重構時的干擾。

---

## 3. 建議處理順序

在不設計新資料表的前提下，建議依下列順序進行。每一步都要先有 L-01 的版本化 DDL。

| 階段 | 內容 | 涵蓋項目 | 說明 |
|---|---|---|---|
| 0 | 建立 baseline、統一環境 | L-01、E-03 | 所有後續變更的前提；baseline 要涵蓋 bf36f18 新增的 `TrhThrottleMetricsHistory` 與 `IX_ApiCallLog_RequestAt` |
| 1 | 資料清查 | A-01、A-03、C-01、J-03 | 加約束前先清出 NULL、重複、孤兒資料，逐筆確認處理方式 |
| 2 | 防重複與防覆寫 | A-01、A-03、F-01、F-02、F-03、H-02 | 唯一約束＋條件式更新，直接降低重複訂票、重複退票、報表重複的風險 |
| 3 | 狀態定義收斂 | B-01～B-05、A-02、A-06 | 業務確認狀態集合後，程式 enum、SystemCodes、CHECK、filtered index 一次對齊 |
| 4 | 索引與查詢寫法 | G-01～G-06 | 先修查詢寫法（G-03），再依查詢計畫建索引，最後移除無用索引 |
| 5 | 型別與長度統一 | D-01～D-05、K-01、K-02 | 欄位型別變更需重建索引，與階段 4 一起排時程 |
| 6 | 報表一致性 | H-01、H-03～H-08 | 確認每個指標的單一公式與資料來源。H-08 改動小，建議不等階段 6 先修 |
| 7 | 個資與保存期限 | I-01～I-04、J-07 | 需先確認法遵要求 |
| 8 | 命名與清理 | L-02～L-05、J-06、C-07 | 可隨各群組重構時順便處理 |

H-08（交易日明細 JOIN 倍增）只需改一段 SQL 條件、不涉及結構變更，也不依賴階段 0 的 baseline，建議不等階段 6 先修，修完確認已匯出的交易日明細是否需重出（Q13）。

標「需重新設計」的項目（C-01 票異動歷史、C-04 候補車次、A-04／A-05 訂單結構、D-06 多值欄位、J-01 審核紀錄、J-03 票價版本、J-04 多語、I-01 呼叫紀錄）留待新資料表設計階段，以本文件的問題描述作為需求輸入。

---

## 4. 待確認事項

| # | 問題 | 影響項目 | 詢問對象 |
|---|---|---|---|
| Q1 | 「有效票」包含哪些 tktSeatStatus？9、10、99 是否應佔唯一槽？ | A-02、B-01 | 業務／PM |
| Q2 | 一張訂購單一個方向是否只會有一個車次？確認購票時車次可以被台鐵改掉嗎？ | A-04、A-05 | 業務、台鐵規格 |
| Q3 | Request.tktCnt 的定義（單程或總張數） | C-03 | PM |
| Q4 | 報表核准（applyIdNo／applyIdAt）流程是否存在、由誰操作 | H-03 | 財務／業務 |
| Q5 | 月／季彙總表與 CSV 的讀取者是誰？是否可以停用 Quarter 表改即時彙總 | H-01、H-04 | 財務／維運 |
| Q6 | train_fare、opagm20 的資料來源與更新頻率；票價選路規則 | J-03、J-05 | DBA／維運 |
| Q7 | 正式區的定序、RCSI 設定、sequence 設定 | D-03、L-02、E-02 | DBA |
| Q8 | 各 Log 表的法定或稽核保存期限 | I-02 | 法遵／資安 |
| Q9 | 已定（2026-12-03）：台灣時間 UTC+8 | K-01 | ─ |
| Q10 | TrhProduct／Video status 1 的正確意義 | B-05 | PM |
| Q11 | `IX_ApiCallLog_RequestAt` 是否已建在正式區？ | L-01、G-05 | 開發／DBA |
| Q12 | `TrhThrottleMetricsHistory` 等新物件由誰、用什麼腳本建立？各環境的欄位型別與索引為何？ | L-01、K-02 | 開發／DBA |
| Q13 | 已匯出給財務的交易日報表明細，是否受 H-08 影響、是否需重出？ | H-08 | 財務 |

---

## 5. 優點與可取之處

以下設計方向正確，重構時建議保留，或作為其他表的範本。

| # | 優點 | 位置 | 重構時的建議 |
|---|---|---|---|
| P1 | 核心業務表有完整的 FK 鏈：Request → Order → Ticket／Train，RequestLeg、RequestTicketNeed 也都參照 Request | 6 個 FK | 保留；補上 A-04、A-07 缺的參照 |
| P2 | 用 DB 唯一索引當防重複的最後一道防線，而不是只靠程式判斷。Ticket 的 filtered unique index 把「同一旅客同方向只能有一張有效票」寫進 DB；程式也確實依賴 `UX_Order_reqOrdrNo_combo` 擋下重複建單 | Ticket 三個 UX、Order UX | 方向正確，只需修正 A-01（NULL）與 A-02（有效票定義） |
| P3 | 用 filtered unique 處理「選填但填了就要唯一」的欄位，不必拿空字串或假值佔位 | `TrhProduct.UX_TrhProduct_holidayId` | 可套用到 Video.videoId（J-02） |
| P4 | 單號用 sequence 產生，不是 `MAX()+1`，同時建單不會撞號 | `seq_Request`、`seq_Order` | 保留，並改為只由 DB 產生（E-01） |
| P5 | 搶單與排程執行權用「一句條件式 UPDATE＋檢查影響列數」，是正確的原子取鎖寫法 | `RequestRepository.cs:243-246`、`ScheduledJobStateRepository.cs:27-38` | 保留，補上持有者檢查（F-01、F-04），並推廣到取消與退票（F-02） |
| P6 | 自然鍵適合的地方直接用自然鍵當 PK，沒有多一個無意義的流水號 | RequestTicketNeed (reqOrdrNo, direction, psgrType)、ScheduledJobState (jobType) | 保留 |
| P7 | 去程與回程拆成 RequestLeg 的獨立列（以 direction 區分），比 Order 用 oTrnNo／rTrnNo 兩欄表示方向更正規化 | RequestLeg、RequestTicketNeed、Train、Ticket | Order 可比照（A-05） |
| P8 | 代碼集中在 SystemCodes，有 sortOrder、isActive，狀態值的意義在 DB 內查得到 | SystemCodes | 保留集中管理；讓程式 enum 與它只維護一份（B-01） |
| P9 | 表與欄位有中文描述（extended properties 232 筆），從 DB 工具就看得到欄位意義 | 全庫 | 保留，並修正與實際行為不符的描述（L-04） |
| P10 | 稽核欄位一致：多數表有 createdAt（預設 `GETDATE()`）、modifiedAt、modifiedBy | 多數業務表 | 保留；統一 modifiedNo 的命名（L-03）與時間來源（K-01） |
| P11 | 保存與台鐵對帳所需的外部識別碼：extOrderNo、traOrderNo、seatUUID、tktNo，可直接逐筆與台鐵比對 | Ticket、報表明細 | 保留，統一型別與長度（D-02） |
| P12 | 報表表把我方資料（internal）與台鐵資料（tra）以 dataSource 並存在同一張表，方便同表比對；applyIdNo／applyIdAt 有「已核准資料不再重算」的概念 | Report* | 概念保留；補唯一鍵（A-03）、核准流程寫入點（H-03） |
| P13 | 維運用的表考慮到處理流程：TransactionErrorLog 有狀態、重試次數、重放結果、處理人與處理說明；JobRunLog 有 traceId；ScheduledJobState 有 isEnabled 開關 | 排程／Log 表 | 保留欄位設計；補保存期限與個資遮罩（I-02、I-03） |
| P14 | 沒有 trigger、stored procedure、view，業務邏輯只在程式裡，行為集中、容易追查，遷移與替換也只需處理程式 | 全庫 | 重構時維持這個原則，DB 只負責約束與索引 |
| P15 | 成長型的表用 bigint identity，沒有溢位疑慮；中文欄位多數用 nvarchar，DB 與欄位定序一致（Chinese_Taiwan_Stroke_CI_AS） | 多數表 | 保留；少數 varchar 存中文的欄位修正（D-04） |

整體來看，問題大多出在「約束沒有補完」與「同一件事有多種寫法」，而不是方向錯誤：核心表的切分（需求單／去回程／訂單／車次／票）與防重複的思路是對的，重構時可以在這個骨架上收斂，不必推倒重來。

---

## 6. 設計策略評價

本節說明各項設計決策為什麼是好的策略、又會在哪裡出問題。對應的問題細節見第 2 節的編號。

### 6.1 整體思路

設計原則可以歸納為：**資料表照業務流程分層（需求→訂單→車次→票），DB 盡量鏡像台鐵端的狀態，規則寫在程式的 SQL 裡，DB 只負責少數關鍵的唯一性。** 這套思路的出發點是對的：

- 本系統是台鐵的代售端，正確性的最終依據在台鐵，直接存台鐵的代碼與識別碼，對帳最直接。
- 業務邏輯只在程式裡（沒有 trigger、procedure），行為集中、好追查。

但這個系統的情境和一般內部工具不同：

- 牽涉金額與實體座位，錯一筆就是客訴或帳務差異。
- 依賴外部系統，呼叫可能逾時、重試、部分成功。
- 多個排程與 API 會同時改同一張單。
- 長期運作、多人維護。

在這種情境下，「規則只寫在程式裡」的成本很高：同一條規則會被不同人在不同 SQL 裡各寫一次，而 DB 不會擋下寫錯的版本。這是本文件多數問題的共同根源。

### 6.2 逐項評價

#### 依業務流程分層：Request／RequestLeg／RequestTicketNeed → Order → Train → Ticket

- **好在哪**：「要訂什麼」（需求單、去回程、各票種張數）與「實際訂到什麼」（訂單、車次、票）分開，符合業務；去回程用 direction 拆成獨立列，比用兩組欄位正規化；核心表之間有 FK。
- **問題在哪**：
  - 中間層太薄：Order 沒有狀態、沒有方向，方向要看 oTrnNo／rTrnNo 哪一欄有值；Train 的 PK 含 trnNo，車次一變 PK 就變，Ticket 也因此無法參照 Train（A-04、A-05）。
  - 「實際訂到的」重複存了「需求」的屬性（乘車日、起訖站），兩邊沒有約束保持一致（C-05）。
- **結論**：分層的方向保留；把「一張訂單一個方向一個車次」確認為規則後，讓 Order／Train 各自承擔明確的職責。

#### Ticket 一張表承載整個生命週期，換票以新增一列表示

- **好在哪**：查一張票只看一張表，電子票、報表、退換票都從同一處讀；換票時舊列保留、新增新列，概念上是保留歷史。
- **問題在哪**：
  - 新票與原票之間沒有連結，報表只能用「同訂單第一張被換掉的票」去猜原票（C-01）。
  - 換票的 UPDATE 不帶狀態條件，會把同一旅客的歷史列（已取消、已退票）一起改掉，保留歷史的設計被寫法抵銷。
  - 訂位、退票、換票三組欄位擠在同一列，大部分列有一半以上欄位是空的，看不出哪些欄位在什麼狀態下才有意義。
- **結論**：「一列一個票的版本」的思路可行，缺的是版本之間的連結，以及「只改目前有效版本」的一致寫法。

#### 用 filtered unique index 表達「同一旅客同方向只能有一張有效票」

- **好在哪**：這是整個設計最值得肯定的決定之一。防重複購票落在 DB，排程重複執行、API 重送都擋得住；filter 讓歷史列可以和有效列共存。
- **問題在哪**：
  - 「有效票」的定義在索引裡一份、各查詢各一份，而且彼此不同（A-02）。
  - 狀態欄位允許 NULL，NULL 列不符合 filter 條件，等於繞過唯一保護（A-01）。
- **結論**：策略正確，要把「有效票」收斂成單一定義，索引與所有查詢共用。

#### 狀態直接存台鐵的代碼

- **好在哪**：不需要對照表，台鐵回什麼就存什麼，與台鐵回應、台鐵報表比對最直接；代碼與中文說明集中在 SystemCodes。
- **問題在哪**：
  - 台鐵代碼與自訂值混在同一欄（SeatStatus 99 是自訂的）。
  - 訂單狀態與座位狀態是兩套代碼，程式卻把座位的 24 寫進訂單狀態（應為 26）（B-02）。
  - 程式沒有 enum，全是數字字面值；自有的需求單狀態 1 又同時代表「處理中」和「待確認」（B-01、B-03）。
- **結論**：存台鐵代碼是好策略，但要清楚區分「台鐵定義的值」和「本系統自訂的值」，並讓程式與 SystemCodes 只維護一份。

#### 冗餘計數：RequestTicketNeed.gotCnt、Request.tktCnt

- **好在哪**：排程不必每次數 Ticket，就能知道還缺幾張。
- **問題在哪**：
  - gotCnt 有兩個寫入點，一個寫絕對值、一個遞增，而且都在 Ticket 的交易之外；遞增那一處還沒帶 direction（C-02）。
  - 計數一旦比實際少，排程就會以為還缺票而重訂，這是會花錢的錯。
  - tktCnt 的定義（單程或總數）與註解、計算方式不一致（C-03）。
- **結論**：冗餘計數本身可以接受，但必須只有一個寫入點、和 Ticket 在同一交易內更新；否則改成即時計算比較安全。

#### 用欄位做鎖：Request.status／lockedAt／lockedBy、ScheduledJobState

- **好在哪**：多台主機共用同一個 DB 就能協調，不需要另外的元件；取鎖用一句條件式 UPDATE，是正確的原子寫法；鎖的狀態直接在 DB 看得到，方便維運。
- **問題在哪**：
  - 只有「取鎖」是原子的，「寫回結果」不檢查自己是否還持有鎖；鎖期限（5 分鐘）又短於最長處理時間，被回收後兩輪排程會同時處理同一張單（F-01）。
  - 取消、退票沒有用同樣的條件式更新，而是先讀出狀態、在程式判斷、再整列寫回（F-02）。
  - 排程鎖釋放時不比對持有者（F-04）。
- **結論**：做法本身正確，缺的是把「條件式更新」貫徹到每一個會改狀態的寫入，而不只是取鎖那一句。

#### 報表：日／月／季各存一張彙總表，明細存快照，我方與台鐵資料並存

- **好在哪**：
  - 匯出快，不必每次從 Ticket 重算。
  - 快照可以把已交付的數字凍結下來（applyIdNo／applyIdAt 的用意）。
  - dataSource 讓我方與台鐵的資料在同一張表逐筆比對。
- **問題在哪**：
  - 日、月、季三份各自從原始資料計算，公式不同，還彼此交叉讀取（H-01）。
  - 沒有唯一鍵，重跑與同時執行會重複（A-03）。
  - 用來凍結資料的核准欄位沒有任何程式寫入，凍結的目的實際上沒有達成（H-03）；而不凍結的部分又因為「刪除＋不存在才新增」的寫法無法正確重算（H-02）。
  - 明細快照只留外部識別碼、沒有回到 Ticket 的一對一參照，bf36f18 為了補申請人資訊而 JOIN Ticket，交易日明細列數就倍增（H-08）。
- **結論**：「存彙總、存快照、並存兩個來源」都是對帳系統的好策略，問題出在實作沒有守住它們各自的前提：同一指標只有一個公式、每個期間只有一列、凍結與重算的邊界明確。

#### 代碼與多語：SystemCodes、TraStaid 把 languageCode 放進 PK

- **好在哪**：所有代碼集中一張表，前端下拉選單、報表顯示都從同一處取，新增代碼不必改結構。
- **問題在哪**：語系放進 PK，其他表無法用 FK 參照站碼或代碼；JOIN 時漏帶語系，補上英文資料後列數就會翻倍；商品表又用另一種多語做法（每語言一欄）（J-04）。
- **結論**：集中管理保留；多語做法統一成一種。

#### Log 表完整保存請求與回應

- **好在哪**：與台鐵有爭議時，可以拿出當時送出與收到的完整內容。
- **問題在哪**：同時存明文和密文，加密沒有保護效果；除 bf36f18 新增的 `TrhThrottleMetricsHistory`（保留 30 天）外，紀錄類表都沒有保存期限；查不到業務單號，只能對 JSON 做 LIKE（I-01、I-02）。
- **結論**：保存原文的目的正確，但要以業務單號可查、敏感欄位遮罩、有期限的方式保存。

#### 沒有 stored procedure／trigger，SQL 寫在程式碼

- **好在哪**：邏輯集中在程式，DB 很單純，替換或遷移都只需處理程式。
- **問題在哪**：
  - 同一條規則在程式碼的不同地方各寫一次，而且寫法不同：「有效票」的狀態集合、日期區間（含不含迄日）、`'internal'`／`'lionTravel'` 字面值、整列更新覆寫預設值（A-02、G-03、H-05、F-03）。
  - 本文件的問題，有很大一部分是「同一件事的第 N 個版本和第一個版本不一樣」。
- **結論**：不用 procedure 是好選擇，但規則要有單一定義處（共用的 SQL 片段、常數、條件式更新的共用方法），而不是每個地方各寫一次。

### 6.3 結論

骨架是對的：業務分層、去回程拆列、用唯一索引防重複購票、條件式 UPDATE 取鎖、對帳資料並存，這些都是這類系統該有的設計。

主要弱點都源自同一件事：**同一條規則散落在很多處，各自寫法不同，而 DB 不會擋下寫錯的那一份。** 三個實際的例子：

- 「有效票」有四種定義，已取消的票被算成已訂。
- 需求單鎖只在取鎖時檢查，寫回時不檢查。
- 報表的凍結機制有欄位、沒有寫入點。

和 health 專案不同，這個系統長期運作、多人維護，又牽涉金額與外部系統，「規則只在程式裡、靠人記得」的代價高很多。所以這裡的改善方向是：

- **讓 DB 守住不能錯的規則**：NOT NULL、CHECK、唯一鍵、補齊 FK。這一點與 health 的結論相反，原因就在上述情境差異。
- **讓每條規則只有一個定義處**：有效票、日期區間、狀態值、條件式更新。
- **讓冗餘資料只有一個寫入點**：計數與快照在同一交易內更新，或改為即時計算。

這三項都可以在現有表上完成，不必改變分層的骨架。
