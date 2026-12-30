# 舊版 SQL 檢查紀錄

取代舊 API 時檢查舊版 SQL 與資料存取的效能問題與競態情況，規則見 `docs/NEW_ARCHITECTURE.md`「取代一支舊 API 的順序」。每支 API 一節。

量測數字為邏輯讀取頁數：SQL Server 以 8 KB 的頁儲存資料，邏輯讀取是查詢過程中讀了幾頁（不論來自記憶體或磁碟），用 `SET STATISTICS IO ON` 取得。它反映查詢要處理多少資料，不受機器忙碌程度影響，比執行時間穩定，適合比較同一支查詢的新舊寫法。

## QueryRequestDetails（2026-12-04）

舊版程式：`LionTech.InAPI.CENTCTRLAPI/Infrastructure/Repositories/Request/QueryRequestDetails/QueryRequestDetailsRepository.cs`、`Application/Services/Request/QueryRequestDetails/QueryRequestDetailsService.cs`。新版：`Centctrl.Api/Features/Requests/QueryRequestDetails.cs`。

| # | 類型 | 問題 | 影響 | 新版的處理 |
|---|---|---|---|---|
| 1 | 效能 | 一次請求執行 4 支查詢（主表、票種數量、行程、車次優先順序），每支都沒有傳入連線，`RepositoryBase` 各自開一條連線、依序執行 | 4 次取用連線與 4 次 DB 往返 | 已處理：一條連線、一次往返（`QueryMultipleAsync` 一個批次） |
| 2 | 效能 | 行程查詢的 CTE `ActualSch` 被引用兩次（`UNION ALL` 上半與 `NOT EXISTS`），Order／Train 聯結與每列的 Ticket `FOR JSON` 子查詢會執行兩次 | 一張需求單只有幾筆資料，影響輕微 | 已處理：訂到的車次與座位各查一次，在程式中組合 |
| 3 | 效能 | 查詢條件的索引 | `Order.UX_Order_reqOrdrNo_combo`、`RequestLeg.UX_RequestLeg_dir`、`RequestTicketNeed` 主鍵、`Train` 主鍵都能用上；`Ticket` 見第 5 項 | 不需處理 |
| 4 | 競態 | 4 支查詢之間沒有一致的時間點，訂票 job 在查詢之間寫入時，同一個回應的各部分可能來自不同時點（例如方向狀態仍是預約中，行程已列出訂到的車次；或取得數量與座位清單張數不同） | 只讀，下次查詢即正確，不會寫壞資料 | 部分處理：合成一個批次縮短時間窗。READ COMMITTED 下同一批次的各敘述仍可能讀到不同時點；完全一致需用 SNAPSHOT 隔離，本機 DB 的 `ALLOW_SNAPSHOT_ISOLATION` 為 OFF，開啟要改資料庫設定。2026-12-04 使用者決定接受現狀，不改用 SNAPSHOT |
| 5 | 效能 | `Ticket` 沒有涵蓋「訂單＋方向＋座位狀態」的索引，查確認成功的座位時整張 `Ticket` 掃描（本機 4032 筆、285 頁） | 讀取量隨車票數成長 | 新版只讀一次 `Ticket`（原本判斷車次是否訂購成功又讀一次，已改為在程式比對座位）。2026-12-04 使用者決定暫不加索引。若之後要加，建議在既有的 `UX_Ticket_passenger` 附加 `INCLUDE (tktSeatStatus, carNo, seatNo)`，不另建重複的索引（要先確認它是唯一索引還是唯一條件約束） |

量測：本機開發 DB，查一張有訂單的去回程需求單，數字為邏輯讀取頁數（越少越好）。「加索引後」是在交易內建立 `Ticket (bookOrdrNo, direction) INCLUDE (tktSeatStatus, carNo, seatNo)`、量完還原的結果。

| 情境 | 舊版 | 新版 |
|---|---|---|
| 目前 | 617 | 318 |
| 加索引後 | 53 | 45 |

## QueryRequestList（2026-12-04，新版完成後補查）

舊版程式：`LionTech.InAPI.CENTCTRLAPI/Infrastructure/Repositories/Request/QueryRequestList/QueryRequestListRepository.cs`、`RepositoryBase.QueryPagedAsync`。新版：`Centctrl.Api/Features/Requests/QueryRequestList.cs`。2026-12-04 依規則重寫 SQL（見下方「重寫」）。

| # | 類型 | 問題 | 影響 | 新版的處理 |
|---|---|---|---|---|
| 1 | 效能 | `Request` 只有主鍵 `reqOrdrNo` 一個索引。排序欄位 `createdAt` 與篩選欄位 `applicantNo`、`status`、`prodProd`、`ordrProd` 都沒有索引，每次查詢都讀完整張 `Request` 再排序；`COUNT` 與分頁兩支查詢各做一次 | 資料量隨時間成長，查詢時間跟著成長。本機 603 筆 | 已處理（2026-12-04 使用者決定）：repo 腳本 `Centctrl.Api/Database/202612041700_add_index_Request_list.sql` 加 `IX_Request_createdAt`、`IX_Request_applicantNo_createdAt`，正式區依 D14 送 DBA |
| 2 | 效能 | 乘車日篩選 `outbound.boardingDate` 在 `RequestLeg` 沒有索引 | 用乘車日查時讀完整張 `RequestLeg`。本機 746 筆 | 已處理：同一支腳本加 `IX_RequestLeg_boardingDate` |
| 3 | 效能 | 新版依規格支援以姓名查申請人，條件為 `stfn_cname LIKE '%…%'`，用不到索引 | 讀完整張 `opagm20`。本機 23534 筆 | 規格要求部分比對，不處理 |
| 4 | 效能 | 處理中（狀態 1）的發車日用每列一次的子查詢取得 | 只對當頁的列執行，條件都有索引，影響輕微 | 不需處理 |
| 5 | 競態 | 排序只用 `createdAt DESC`，`createdAt` 為 `datetime`（精度約 3 毫秒），同時建立的需求單排序不固定，翻頁時同一筆可能出現在兩頁或被跳過 | 本機沒有重複的 `createdAt`；同時建單時才會發生 | 已處理（2026-12-04 使用者決定）：排序加第二順位 `reqOrdrNo DESC`，規格寫入行為與變更紀錄，`差異_建立時間相同時的排序` 測試 |
| 6 | 競態 | 總筆數與當頁資料是兩支查詢；翻頁之間有新需求單建立時，後面的頁會整體位移一筆 | 只讀，分頁列表的一般現象 | 2026-12-04 使用者決定接受現狀 |

重寫（2026-12-04）：
- 篩選條件只用 `Request` 的欄位，乘車日與申請人姓名改用 `EXISTS`／`IN` 子查詢。計算總筆數與挑出當頁只讀 `Request`（與索引），當頁的需求單號確定後才聯結行程、申請人、編輯人。
- 處理中的發車日：原本去回程各一個子查詢，改為一次讀出該需求單的訂單，依方向用 `ROW_NUMBER` 各挑一筆，只對當頁、狀態為處理中的需求單執行。
- `opagm20.stfn_stfn` 是 `varchar`、`Request` 的員編是 `nvarchar`，直接聯結時 SQL Server 會把整張 `opagm20` 轉型後比對（本機量測時整張掃描）。聯結時把員編轉成 `varchar`，改用主鍵直接找。
- 確認成功的座位狀態條件（5、8、99）與 QueryRequestDetails 共用 `Shared/Db/TicketSeatSql.cs`。

量測：本機開發 DB（603 筆需求單），每種情境都只取第 1 頁、每頁 10 筆，數字為邏輯讀取頁數（越少越好）。括號內是符合篩選條件的總筆數（即回應的 rowCount），不是回傳的筆數。

| 篩選條件 | 舊版 | 新版 |
|---|---|---|
| 不帶條件 | 399 | 87 |
| 依員編 | 29 | 4 |
| 依乘車日（總共 1 筆符合） | 21 | 22 |
| 依乘車日（總共 106 筆符合） | 699 | 562 |
| 依姓名 | 3409 | 2460 |

新版先挑出當頁的需求單號，再回頭查這幾筆的需求單與行程，每筆多讀幾頁；符合的筆數很少時這段額外讀取比省下的多，所以「總共 1 筆符合」多 1 頁。符合的筆數多時，省下的讀取遠大於額外讀取。

## SerpSingleSignOn（2026-12-14）

舊版程式：`LionTech.InAPI.CENTCTRLAPI/Application/Services/SerpVerification/SerpSingleSignOn.cs`、`Infrastructure/HttpClients/SerpVerification/Client/SerpVerificationAPI.cs`、`Common/Auth/CookieSignInService.cs`。舊版不查 DB，只呼叫 SERP 並寫一筆 `ApiCallLog`。

| # | 類型 | 問題 | 影響 | 新版的處理 |
|---|---|---|---|---|
| 1 | 機密 | 呼叫 SERP 的完整網址（含 `SessionID`）寫進 `ApiCallLog.requestJson` | `SessionID` 是 SERP 發的登入憑證，看得到這張表的人就拿得到 | 2026-12-14 決定：照樣寫 `ApiCallLog`，`SessionID` 記成 `***` |
| 2 | 紀錄 | SERP 沒有回應或回應無法解析時直接丟例外，`ApiCallLog` 不會有紀錄 | 登入失敗時查不到 SERP 呼叫紀錄 | 2026-12-14 決定：失敗也寫一筆 |

## QueryOrderList（2026-12-16）

舊版程式：`LionTech.InAPI.CENTCTRLAPI/Infrastructure/Repositories/Orders/OrdersRepository.cs`（`OrderListAsync`）、`RepositoryBase.QueryPagedAsync`。新版：`Centctrl.Api/Features/Orders/OrderList.cs`。

| # | 類型 | 問題 | 影響 | 新版的處理 |
|---|---|---|---|---|
| 1 | 效能 | 衍生資料表對每一張需求單都算出訂購單號、去回程車次（`FOR XML PATH` 串接）、旅客數、需求數量，再套用篩選與分頁；`COUNT` 與分頁兩支查詢各算一次 | 讀取量隨需求單總數成長，與當頁筆數無關。本機不帶條件 22517 頁 | 已處理：篩選條件只用 `Request` 的欄位與 `EXISTS`，當頁的需求單號放進表變數後，才為這幾筆算訂購單號、需求數量與車次 |
| 2 | 效能 | 篩選條件寫成 `CASE WHEN ISNULL(@p, ' ') = ' ' THEN '1' ELSE 欄位 END = ...`，沒帶條件時也要逐列計算，帶了條件也用不到索引 | 依員編查詢與不帶條件一樣讀完整張表（本機 22549 頁） | 已處理：有帶的條件才加進 `WHERE`，直接比對欄位 |
| 3 | 效能 | `opagm20.stfn_stfn`（varchar）與 `Request.applicantNo`（nvarchar）直接聯結 | 整張 `opagm20` 轉型後比對 | 已處理：與 RequestList 相同，把員編轉成 varchar 再聯結 |
| 4 | 效能 | `Ticket` 沒有以訂購單號開頭、且涵蓋所有座位狀態的索引（`UX_Ticket_passenger` 是篩選索引，排除 6、7、8、23、24）。「有列出的車票」的條件要掃描整張 `Ticket` | 新版不帶條件時每次讀完整張 `Ticket`（本機 13923 筆、926 頁）；依發車日查時執行計畫改為對每張需求單各掃描一次（59 次、50990 頁） | 已處理（2026-12-16 使用者決定）：repo 腳本 `Centctrl.Api/Database/202612161500_add_index_Ticket_bookOrdrNo.sql` 加 `IX_Ticket_bookOrdrNo_direction (bookOrdrNo, direction) INCLUDE (tktSeatStatus)`，正式區依 D14 送 DBA。量測見下表 |
| 5 | 競態 | 排序只用 `createAt DESC`（格式化後的字串），同時建立的需求單排序不固定，翻頁時可能重複或跳過 | 同時建單時才會發生 | 已處理：排序加第二順位 `reqOrdrNo DESC`，規格寫入行為 |
| 6 | 競態 | 總筆數與當頁資料是兩支查詢 | 只讀，分頁列表的一般現象 | 接受現狀（與 RequestList 相同） |
| 7 | 競態 | 全部用 `WITH (NOLOCK)`，可能讀到訂票 job 尚未 commit 的訂購單與車票 | 列表可能出現之後被回滾的資料 | 已處理：不用 `NOLOCK` |
| 8 | 可測試性 | SQL 寫死資料庫名稱 `[Centctrl].[dbo]`，不論連線設定的資料庫為何都查 `Centctrl` | 舊版不能在測試用的 `CentctrlTest` 上跑黑箱測試 | 已處理：新版不寫資料庫名稱。舊版也已拿掉（2026-12-29，`OrdersRepository.cs` 列表與明細共 21 處，其他沒有更動），`OrderListTests` 的 `對照_` 測試直接與舊版比對 |

## QueryOrderDetails（2026-12-16）

舊版程式：`OrdersRepository.OrderDetailsAsync`、`Application/Services/Orders/OrdersService.cs`、`TicketRepository.GetPsgrType45DiffCntAsync`、`RequestRepository.GetByExtOrderNoAsync`。新版：`Centctrl.Api/Features/Orders/OrderDetail.cs`。

| # | 類型 | 問題 | 影響 | 新版的處理 |
|---|---|---|---|---|
| 1 | 效能 | 愛心愛陪票數差每個台鐵訂單號查一次（N+1），每次各開一條連線；查詢條件 `traOrderNo = @x` 沒有限定座位狀態，用不到篩選索引 `UX_Ticket_traOrderNo`，每次掃描整張 `Ticket` | 台鐵訂單號多的需求單讀取量很大（本機 800 張車票的需求單 56318 頁） | 已處理：一個台鐵訂單號只屬於一張需求單（2026-12-16 使用者確認），改用明細已讀出的車票在程式中計算，不再另外查詢 |
| 2 | 效能 | 車票、需求單、票數差分別查詢，每支都沒有傳入連線，`RepositoryBase` 各自開一條連線依序執行 | 2＋N 次取用連線與 DB 往返 | 已處理：一條連線、一次往返（`QueryMultipleAsync`） |
| 3 | 效能 | 同 QueryOrderList 第 4 項：依訂購單號找車票要掃描整張 `Ticket` | 每次讀完整張 `Ticket` | 已處理（同 QueryOrderList 第 4 項） |
| 4 | 正確性 | 每列以 `LEFT JOIN Train ON bookOrdrNo AND direction` 補起訖站，`Train` 的主鍵含車次，同一訂購單同一方向有兩筆車次時該旅客會重複出現 | 依 `Order` 的唯一約束目前一張訂購單只對應一個車次，實際不會發生 | 已處理：取該訂購單、該方向、該組車次的那一筆 |
| 5 | 競態 | 各支查詢之間沒有一致的時間點 | 只讀，下次查詢即正確 | 部分處理：合成一個批次縮短時間窗；不改用 SNAPSHOT（與 QueryRequestDetails 相同，2026-12-04 決定） |
| 6 | 正確性 | 可退票、可更改票種用 SQL 的 `GETDATE()` 判斷 | 時間無法在測試中替換（D10） | 已處理：由程式以注入的時鐘判斷 |
| 7 | 競態 | 全部用 `WITH (NOLOCK)` | 可能讀到尚未 commit 的車票 | 已處理：不用 `NOLOCK` |
| 8 | 可測試性 | 同 QueryOrderList 第 8 項：車票查詢寫死 `[Centctrl].[dbo]`，需求單與票數差卻查連線設定的資料庫 | 測試時三支查詢讀到不同資料庫 | 已處理：新版不寫資料庫名稱，舊版也已拿掉（同 QueryOrderList 第 8 項），`OrderDetailTests` 的 `對照_` 測試直接與舊版比對 |

量測：本機開發 DB（需求單 1757 筆、訂購單 1353 筆、車票 13923 筆），數字為邏輯讀取頁數（越少越好）。列表取第 1 頁、每頁 10 筆。「新版加索引」是套用 `IX_Ticket_bookOrdrNo_direction` 後的結果（先在交易內建立量測，套用後重量，數字相同）。

| 情境 | 舊版 | 新版 | 新版加索引 |
|---|---|---|---|
| 列表，不帶條件 | 22517 | 3490 | 944 |
| 列表，依員編（符合 800 筆） | 22549 | 3493 | 6153 |
| 列表，依發車日 | 17270 | 104046 | 1642 |
| 明細，去回程 8 張車票 | 3763 | 943 | 50 |
| 明細，800 張車票 | 56318 | 949 | 1248 |

不加索引時，依發車日查詢比舊版差：符合的需求單估計筆數少，SQL Server 改用逐筆比對，每張需求單各掃描一次 `Ticket`。加索引後依員編（800 筆符合）與 800 張車票的明細讀取量變多：索引只有訂購單號、方向、座位狀態，其他欄位要逐筆回主表取，筆數極多時才比整張掃描（926 頁）多。本機每張需求單平均 12.8 張車票，800 張以上的只有少數幾筆。明細的數字是愛心愛陪票數差改由程式計算之後量的。

## GetCodeList（2026-12-16）

舊版程式：`LionTech.InAPI.CENTCTRLAPI/Infrastructure/Repositories/Common/GetCodeList/GetCodeListRepository.cs`、`Application/Services/Common/GetCodeListService/GetCodeListService.cs`。新版：`Centctrl.Api/Features/Code/CodeList.cs`。`SystemCodes` 共 200 筆，主鍵 `(codeType, codeValue, languageCode)`。

| # | 類型 | 問題 | 影響 | 新版的處理 |
|---|---|---|---|---|
| 1 | 正確性 | `lang` 為空字串時不加語系條件 | 所有語系混在一起回傳，同一代碼值出現兩次 | 已處理（2026-12-16 使用者決定）：`lang` 必填，只接受 `zh_TW`、`en_US` |
| 2 | 正確性 | `types` 為空陣列時不加類別條件 | 回傳全部類別，含畫面不用的 103 筆 `TRHErrorCode` | 已處理（2026-12-16 使用者決定）：至少一個類別，空陣列回 400 |
| 3 | 正確性 | 不看 `isActive`、不用 `sortOrder`，依代碼值的數字排序 | 停用的代碼仍會出現；縣市不是照設定的順序 | 已處理（2026-12-16 使用者決定）：排除 `isActive = 0`，依 `sortOrder` 排序 |
| 4 | 效能 | `codeType IN @codeTypeList` 以 nvarchar 參數比對 varchar 欄位 | 欄位要轉型才能比對；表只有 200 筆，影響小 | 已處理：參數用 varchar |

## GetTrainStationList（2026-12-16）

舊版程式：`LionTech.InAPI.CENTCTRLAPI/Infrastructure/Repositories/Common/GetTrainStationList/GetTrainStationListRepository.cs`、`Application/Services/Common/GetTrainStationList/GetTrainStationListService.cs`。新版：`Centctrl.Api/Features/Station/StationList.cs`。`TraStaid` 共 484 筆，主鍵 `(staid, languageCode)`。

| # | 類型 | 問題 | 影響 | 新版的處理 |
|---|---|---|---|---|
| 1 | 正確性 | 只依 `citycode` 排序 | 同縣市內、常用車站的順序不固定 | 已處理（2026-12-16 使用者決定）：依車站代碼排序 |
| 2 | 正確性 | 常用車站也依縣市分組，與甲方規格（整份放在 key `00000`）不同 | 前端兩種都能讀 | 已處理（2026-12-16 使用者決定）：照甲方規格用 `00000` |
| 3 | 正確性 | `lang` 為空字串時不加語系條件 | 所有語系混在一起回傳 | 已處理：同 GetCodeList 第 1 項 |
| 4 | 正確性 | `commonUse` 為非 null 的 bool，沒帶時當成 false | 漏帶時不會報錯，直接回全部車站 | 已處理：必填 |

## QueryRemainSeats（2026-12-16）

舊版程式：`LionTech.InAPI.CENTCTRLAPI/Application/Services/Tickets/QueryRemainSeats/QueryRemainSeatsService.cs`、`Application/Services/Utility/AvailableSeatService.cs`（TRH009）、`Infrastructure/Repositories/Request/QueryBookingTimeAndBookedCount/`（已預訂張數）。新版：`Centctrl.Api/Features/Seat/SeatQuery.cs`。

| # | 類型 | 問題 | 影響 | 新版的處理 |
|---|---|---|---|---|
| 1 | 效能 | 每個方向前、後 8 小時兩次 TRH009 依序送出，來回 4 次依序 | 使用者等待時間為 4 次呼叫的總和 | 已處理（2026-12-16 使用者決定）：同時送出，每次各自向限流取額度 |
| 2 | 效能 | TRH009 共用舊 client 的重試設定：單次 5 秒、最多重試 10 次、總逾時 60 秒，限流排隊算在單次逾時內（RECHECK N-01） | 台鐵忙碌時使用者可能等一分鐘 | 已處理（2026-12-16 使用者決定）：重試 1 次、總逾時 15 秒；限流排隊不算在單次逾時內 |
| 3 | 正確性 | 前後兩段在查詢時間點重疊，結果直接接起來 | 剛好在查詢時間的車次出現兩次；順序是台鐵各段回傳的順序 | 已處理（2026-12-16 使用者決定）：以列車日期＋車次去重，依出發時間、車次排序 |
| 4 | 正確性 | 不檢查查詢時間是否晚於今天（甲方規格要求） | 無效的查詢也打台鐵 | 已處理（2026-12-16 使用者決定）：當日或更早回 400，不打台鐵 |
| 5 | 正確性 | needReturn 為 true 但沒帶回程欄位時，先查完去程才回 400 | 去程的兩次台鐵呼叫白送 | 已處理：送出前檢核，回 400 |
| 6 | 效能 | 已預訂張數的有效車票與處理中需求單分兩支查詢，各開一條連線同時執行 | 每個方向 2 條連線 | 已處理：一句 SQL；去回程共用一條連線 |
| 7 | 正確性 | 有效車票採計的座位狀態含 7（已取消）、8（已退票）與 24（代售業者購票取消） | 已取消、已退票、購票失敗的車票也算進已預訂張數 | 已處理（2026-12-29 使用者決定，取代 2026-12-16 照舊版保留的決定）：新版只採計 5、23、99。6（已換票的舊票）也不採計，否則換票後又退票的旅客仍會算一張。`差異_已取消_購票取消_已退票的車票不算已預訂` 測試 |
| 8 | 正確性 | 不檢查訂位人數，原樣送給 TRH009（台鐵規定 1～9）；新版一開始自行照抄台鐵限制，事後才確認 | 超出範圍時仍打台鐵；超過 9 人時送出的張數不符台鐵規定（須為 1~9） | 已處理（2026-12-17 使用者決定）：訂位人數 1～99（從餘座查詢建立需求單時會用到），超出回 400、不打台鐵；超過 9 時以 9 張向台鐵查詢 |

## QueryBookingTimeAndBookedCount（2026-12-16）

舊版程式：`LionTech.InAPI.CENTCTRLAPI/Application/Services/Request/QueryBookingTimeAndBookedCount/QueryBookingTimeAndBookedCountService.cs`、`Infrastructure/Repositories/Request/QueryBookingTimeAndBookedCount/QueryBookingTimeAndBookedCountRepository.cs`。新版：`Centctrl.Api/Features/Requests/RequestBookingInfo.cs`，已預訂張數與 SeatQuery 共用 `Centctrl.Api/Shared/Db/BookedCount.cs`，可訂窗口共用 `Centctrl.Api/Shared/BookingWindow.cs`。

| # | 類型 | 問題 | 影響 | 新版的處理 |
|---|---|---|---|---|
| 1 | 效能／競態 | 有效車票與處理中需求單分兩支查詢，各開一條連線同時執行 | 每次 2 條連線；兩支查詢讀到的時間點不同 | 已處理：與 QueryRemainSeats 第 6 項相同，一句 SQL |
| 2 | 正確性 | 有效車票採計的座位狀態含 7、8 與 24 | 同 QueryRemainSeats 第 7 項 | 已處理：新版不採計（同 QueryRemainSeats 第 7 項的決定） |
| 3 | 正確性 | 候選車次去重分大小寫，SQL 比對不分大小寫 | `101a` 與 `101A` 各回一筆、張數相同 | 已處理：去重與對應結果都不分大小寫 |

## GetFile（2026-12-16）

舊版程式：`LionTech.InAPI.CENTCTRLAPI/Controllers/Common/Actions/CommonController.GetFileController.cs`。新版：`Centctrl.Api/Features/Files/FileGet.cs`。沒有 SQL，問題都在存取控制與回傳內容。

| # | 類型 | 問題 | 影響 | 新版的處理 |
|---|---|---|---|---|
| 1 | 安全 | 免登入（`AllowAnonymous`） | 退票證明（檔名為客戶代號_票號_時間.pdf）任何人知道檔名就能下載 | 已處理（2026-12-16 使用者決定）：需要登入；產品圖片需要 `product.read`、退票證明需要 `order.read` |
| 2 | 安全 | 不限副檔名，`image/` 開頭的一律內嵌顯示；產品圖片上傳只檢查檔名含 `.jpg` 等字樣 | `a.jpg.svg` 能上傳，再以 `image/svg+xml` 內嵌回傳，svg 可夾帶腳本 | 已處理（2026-12-16 使用者決定）：產品圖片只回 jpg、jpeg、png、gif，退票證明只回 pdf，其他當作查無檔案 |
| 3 | 正確性 | 另有規格沒寫的類別 `ReportWeeklyCsv`；規格的 `Video` 沒有任何上傳程式 | 前端只用 ProductImage、RefundDoc | 已處理（2026-12-16 使用者決定）：只收 ProductImage、RefundDoc，其他類別用到時再加 |
| 4 | 正確性 | 新版自行加了三項檔名檢核，事後才確認：長度 ≤255、含作業系統不能用在檔名的字元、含反斜線，回 400（長度回「檔案名稱最多 255 字」，另兩項回「檔案名稱不正確」） | 正式環境檔案根目錄為 `C:\FileData\...`（`appsettings.json`），是 Windows。舊版在 Windows 上遇到這三種檔名同樣回 400：反斜線被 `Path.GetFileName` 當成路徑分隔而回「fileName 檔名不合法」；不能用的字元與超過 255 字的檔名存不進去，回「查無檔案資料」。差別只在訊息 | 已處理（2026-12-17 使用者決定）：保留；寫成差異測試 `差異_檔案名稱不正確` |

## CancelRequest（2026-12-18）

舊版程式：`LionTech.InAPI.CENTCTRLAPI/Application/Services/Request/CancelRequestService.cs`、`Infrastructure/Repositories/Request/RequestRepository.cs`。新版：`Centctrl.Api/Features/Requests/RequestCancel.cs`。

| # | 類型 | 問題 | 影響 | 新版的處理 |
|---|---|---|---|---|
| 1 | 競態 | 交易內以 `WITH (NOLOCK)` 讀需求單、在程式判斷狀態，最後以讀到的整筆資料無條件 `UPDATE`。訂票 job 的 `TryClaimAsync` 在讀取與更新之間把狀態從 2 改成 1 時，取消仍會成功並把狀態覆寫為已取消 | job 照樣向台鐵訂票，需求單顯示已取消卻有車票 | 2026-12-18 使用者決定：以條件式更新 `UPDATE … WHERE status IN (2, 6)`，影響 0 筆時重讀狀態回對應錯誤；取消與 job 接手只有一方成功 |
| 2 | 效能 | 需求單、方向、票種分三次查詢，方向逐筆 `UPDATE` | 一張單最多兩個方向，影響輕微 | 已處理：取得張數合併在條件式更新的同一個批次 |

## CreateRequest（2026-12-21）

舊版程式：`LionTech.InAPI.CENTCTRLAPI/Application/Services/Request/CreateRequestService.cs`、`Infrastructure/Repositories/Request/RequestRepository.cs`、`RequestLegRepository.cs`、`RequestTicketNeedRepository.cs`。新版：`Centctrl.Api/Features/Requests/RequestCreate.cs`、`Centctrl.Api/Shared/Http/Idempotency.cs`。

| # | 類型 | 問題 | 影響 | 新版的處理 |
|---|---|---|---|---|
| 1 | 重送 | 沒有重複送出防護。前端的 `submittingRef` 只擋同一個頁面的連點 | 回應逾時後重送、或重新整理後再送，會建出第二張需求單並重複訂票 | 2026-12-21 使用者決定：`Idempotency-Key` 標頭（UUID）必填，紀錄表 `IdempotencyKey` 與需求單在同一個交易內寫入，以 `UPDLOCK, HOLDLOCK` 讓同時送出的請求依序處理；只記錄成功的請求，保留 48 小時；同一個識別碼內容不同時回 422／S4220 並帶出第一張單號 |
| 2 | 寫入 | 需求數量逐筆 `INSERT`，請求中同一個身分票種出現兩次時違反主鍵 | 回 500，`rDesc` 帶出 DB 的錯誤訊息（含資料表與鍵值） | 2026-12-21 使用者決定的規則「身分票種不可重複」：檢核時回 400 |
| 3 | 效能 | 需求單、各方向、各票種需求數量逐筆 `INSERT`，一張去回程、五種票種的單要 13 次往返 | 交易持有鎖的時間隨往返次數增加 | 已處理：一個批次寫入，一次往返 |
| 4 | 時間 | 單號的日期由 `Request.reqOrdrNo` 的預設值以 DB 的 `GETDATE()` 產生，建立時間由程式的 `DateTime.Now` 產生 | 兩者來源不同 | 已處理：單號日期與建立時間都用程式的台灣時間（D10），流水號沿用 `seq_Request` |
| 5 | 寫入 | 來源 IP 原樣寫入 `creatorIp`（`nvarchar(30)`），完整的 IPv6 位址最長 39 字 | 從 IPv6 位址連入時寫入失敗，回 500 | IPv4 對應的 IPv6 位址轉回 IPv4，超過 30 字的部分截掉 |


## QueryProductList（2026-12-21）

舊版程式：`LionTech.InAPI.CENTCTRLAPI/Infrastructure/Repositories/Product/ProductRepository.cs`（`ProductListAsync`、`ProductListCountAsync`）、`Application/Services/Product/ProductService.cs`（`GetProductList`、`MapToProductList`）。新版：`Centctrl.Api/Features/Products/ProductList.cs`。

| # | 類型 | 問題 | 影響 | 新版的處理 |
|---|---|---|---|---|
| 1 | 效能 | 總筆數的查詢把所有符合條件的 `productRowId` 讀回程式再數筆數 | 筆數越多，傳回的資料越多 | 已處理：`COUNT(*)`，與當頁同一次往返 |
| 2 | 效能 | 當頁以 `SELECT *` 讀出整列，含簡介、注意事項等最長 4000 字的欄位與英文欄位 | 每頁多讀用不到的大段文字 | 已處理：只讀列表需要的欄位 |
| 3 | 效能 | `TrhProduct` 只有主鍵與 `holidayId` 唯一索引；狀態、申請人、主題的篩選都讀整張表。新版的主題改為部分符合（`LIKE '%…%'`），本來就用不到索引 | 本機 74 筆 | 資料量小，不處理 |
| 4 | 競態 | 當頁的查詢加 `NOLOCK`、總筆數的查詢沒有加，兩支查詢的資料可能不一致，也可能讀到還沒確定的寫入 | 只讀 | 已處理：不加 `NOLOCK`，兩支查詢同一次往返 |
| 5 | 時間 | 等待天數以應用程式主機的 `DateTime.Now` 計算 | 主機時區不是台灣時，跨日前後差一天 | 已處理：台灣時間的今天（D10）。算法見下方 |

等待天數（2026-12-21 使用者決定）：DB 沒有進入審核中的時間（同步排程變成審核中時不寫時間），起點維持舊版的 `submitedAt`（送到台鐵當天）。暫存為 0；草稿、審核中算到今天；退回、審核完成凍結在 `appliedAt`。舊版有 `appliedAt` 就相減，退回後再次送審時 `submitedAt` 晚於上一次的 `appliedAt`，得到負數；新版依狀態決定，`差異_等待天數_退回後再次送審` 測試。

其他行為差異（2026-12-21 使用者決定，各有 `差異_` 測試）：主題改為部分符合；申請日期只回日期；不回傳前端沒有讀取的上架日期起迄。

## QueryProductDetails（2026-12-21）

舊版程式：同上 `ProductRepository.cs`（`ProductByIdAsync`、`ProductDetailAsync`）、`ProductService.GetProductDetail`。新版：`Centctrl.Api/Features/Products/ProductDetail.cs`。

| # | 類型 | 問題 | 影響 | 新版的處理 |
|---|---|---|---|---|
| 1 | 參數 | `productRowId` 是 `bigint`，查詢參數卻以 `DbType.Int32` 傳入 | 產品 Id 超過 2147483647 時查詢失敗 | 已處理：以 `Int64` 傳入 |
| 2 | 效能 | 提案與產品說明分兩次查詢，各開一條連線 | 一次請求兩次往返 | 已處理：同一次往返讀兩個結果集 |
| 3 | 順序 | 產品說明的查詢沒有 `ORDER BY`，順序由 SQL Server 決定。寫入時是整份刪除後依畫面順序新增，流水號的順序就是畫面順序 | 目前查詢走 `productRowId` 索引，回傳的通常是流水號順序，但沒有保證 | 已處理（2026-12-21 使用者決定）：`ORDER BY productDescId`。結果與舊版目前相同，不寫 `差異_` 測試 |
| 4 | 判斷 | 查無資料以「`holidayOrigId` 是空白」判斷：查不到時 repository 回一個空的物件，再看它的 `holidayOrigId` | `holidayOrigId` 是 NOT NULL，舊版寫入時一定有值，所以結果與「查不到」相同 | 新版只以查不到判斷 |

其他行為差異（各有 `差異_` 測試）：不回傳前端沒有讀取的旅行社產品編號（2026-12-21 使用者決定）；需要 `product.read`；退回原因沒有值時回 `""`。

## GetHolidayList（2026-12-21）

舊版程式：同上 `ProductRepository.GetHolidayListAsync`、`ProductService.GetHolidayList`。新版：`Centctrl.Api/Features/Holidays/HolidayList.cs`。

| # | 類型 | 問題 | 影響 | 新版的處理 |
|---|---|---|---|---|
| 1 | 時間 | 條件 `departDateE >= GETDATE() + 3` 以 DB 主機的時間比到時分秒 | 活動日期迄在今天加 3 天的行程，過了它的時分秒就不列出；結束在 00:00 的行程（本機 22 筆）整天都不列出，但建立需求單當天仍可選那一天 | 已處理（2026-12-21 使用者決定）：台灣時間今天加 3 天的 00:00，只比日期，與建立需求單最早可選的發車日共用 `BookingWindow.MinAdvanceDays`。`差異_活動日期迄只比日期` 測試 |
| 2 | 效能 | 狀態與活動日期迄沒有索引，讀整張表 | 本機 74 筆 | 資料量小，不處理 |

其他行為差異：新版是 POST（GUIDE：GET 只用在回應為檔案的 API）；不回傳甲方規格沒有的 `rowCount`（`差異_不回傳筆數` 測試）。

## CreateProductProposal、DeleteProductProposalTemp、UploadProductImage、DeleteProductImage（2026-12-21）

舊版程式：`LionTech.InAPI.CENTCTRLAPI/Controllers/Product/ProductController.cs`、`Application/Services/Product/ProductService.cs`、`Application/Services/TRH101/TRH101Service.cs`、`Infrastructure/Repositories/TRH101/TRH101Repository.cs`、`Application/Services/UploadfileService.cs`、`Application/Services/TrhSFTP/TrhSFTPService.cs`。新版：`Centctrl.Api/Features/Products/`（ProductSave、ProductSubmit、ProductCopy、ProductDelete、ProductImageUpload、ProductImageDelete），`CreateProductProposal` 依 action 拆成前三支。

| # | 類型 | 問題 | 影響 | 新版的處理 |
|---|---|---|---|---|
| 1 | 權限 | 四支都只要登入；更新的 SQL 只以 `productRowId` 找資料，不檢查申請人與狀態 | 任何登入者都能修改、送審、刪除任何人任何狀態的提案，覆蓋別人提案的圖片 | 已處理（2026-12-21 使用者決定）：需要 `product.operate`；除了複製，只能操作自己的暫存（404／403／422 B2001） |
| 2 | 交易 | 送審寫兩次 DB，中間上傳 SFTP、呼叫 TRH101，全程沒有交易，每條 SQL 各開連線 | 中途失敗時第一次寫入已生效 | 已處理：內容寫入（含產品說明）在一個交易內；外部呼叫不能放進交易，失敗時內容保留為暫存（使用者決定） |
| 3 | 重送 | TRH101 的 client 在逾時、WAF、S00450 時最多重試 10 次 | 逾時重試可能在台鐵建立多張申請單 | 已處理：TRH101 不重試（新架構會改變台鐵狀態的電文一律不重試）；送出後沒有回應時回「台鐵沒有回應，無法確定是否已收件」 |
| 4 | 競態 | 同一筆提案同時送審兩次，兩次都呼叫台鐵 | 台鐵端多一張申請單 | 已處理：同一筆提案的送審以 applock 排隊，第一次成功後第二次回 B2001；加上重複送出防護（使用者決定） |
| 5 | 狀態 | 送審失敗寫 `status=0, apiSuccess=0`，符合舊版送審排程的條件，排程被觸發時會自動重送；修改已退回提案再送審（edit 模式）成功後寫成 `status=0, apiSuccess=0`、清掉送審日 | 使用者修改中的內容可能被排程送出；edit 模式成功後兩個排程都不再處理 | 已處理（使用者決定）：失敗時維持暫存、`apiSuccess=1`，原因記在 `errorMessage`；前端沒有 edit 模式，新版不提供 |
| 6 | SFTP | 依檔案紀錄 `FilesLog` 上傳這筆的所有檔案；台鐵端已有同名檔案時不上傳但視為成功；上傳失敗也回成功（一律回空字串）；設定鍵讀 `RetryDelaySeconds`，appsettings 是 `RetryIntervalSeconds` | 換過的圖片送不到台鐵；上傳失敗仍呼叫 TRH101 | 已處理：只上傳內容用到的圖片，覆蓋同名檔案，失敗時不呼叫台鐵、回 503 |
| 7 | 圖片 | 先寫檔才解析檔名開頭的產品 Id；開頭不是數字時檔案已留在磁碟再回 500；超過大小上限的錯誤被包成 500；寫入路徑以字串相接 | 留下孤兒檔案；錯誤代碼不對 | 已處理：先檢查檔名格式（`{產品Id}-{t/c}{1～5}.{副檔名}`）、擁有者、大小、檔頭與寬高，再寫到暫存檔後換名；錯誤回 400 |
| 8 | 刪除 | 刪除暫存時先刪檔案才刪 DB，沒有交易；沒帶 Id 時以 0 執行，會刪掉 `HolidayRowId=0` 的檔案紀錄與檔案 | 刪除失敗時檔案已不見；誤刪檔名不含產品 Id 的上傳 | 已處理：先在交易內刪除提案、產品說明與檔案紀錄，提交後依檔名規則刪這筆的圖片；產品 Id 必填 |
| 9 | 複製 | 圖片改名用字串取代 `{舊Id}-`；說明圖片找不到檔案時保留原檔名；旅行社產品編號沿用來源 | 檔名中間相同字串也被換掉；新提案指向來源的圖片 | 已處理（使用者決定）：依檔名規則改名，找不到的圖片不複製，旅行社產品編號用新的 Id |
| 10 | 暫存 | 判斷寫成 `productRowId > 1`，產品 Id 1 會被當成新建 | 產品 Id 1 的暫存無法更新 | 已處理：有帶產品 Id 就是更新 |
| 11 | 其他 | 價格敘述的每一串數字轉千分位（年份、電話也轉）；`pics`、`descList` 傳 null 時 500；TRH101 以 `.GetAwaiter().GetResult()` 同步等待；`File.OpenRead` 的 stream 沒有 dispose | — | 已處理：不轉千分位（使用者決定）；其餘改為一般的非同步寫法 |

不再寫入 `FilesLog`：前端 4 支寫入 API 同一次改接，之後舊版的寫入功能不會被呼叫；新版刪除時一併刪掉舊紀錄（2026-12-21 使用者決定）。

舊版複製時把旅遊類型清成空白（`'' AS [holidayType]`），程式看不出原因，新版照做，待確認。

## 報表查詢 9 支（2026-12-23）

QueryDailySettlementList、QueryDailySettlementDetail、QueryBoardingSalesStatList、QueryBoardingSalesStatDetail、QueryBoardingMonthlyList、QueryMonthlySettlementList、QueryBoardingQuarterlyList、QueryQuarterlySettlementList、QueryMonthlyRefundDetail。

舊版程式：`LionTech.InAPI.CENTCTRLAPI/Controllers/Report/ReportController.cs`、`Application/Services/Report/ReportService.cs`、`Infrastructure/Repositories/Report/ReportRepository.cs`、`ReportRefundRepository.cs`。新版：`Centctrl.Api/Features/Reports/`（ReportTransSales、ReportTransSalesDetail、ReportBoardingSales、ReportBoardingSalesDetail、ReportBoardingMonthly、ReportTransMonthly、ReportBoardingQuarterly、ReportTransQuarterly、ReportRefundDetail）。

| # | 類型 | 問題 | 影響 | 新版的處理 |
|---|---|---|---|---|
| 1 | 效能 | 兩張明細表 `ReportDetailDailyTrans`、`ReportDetailDailyBording` 只有主鍵，查一天的明細要掃整張表 | 本機交易日明細 13435 筆，資料量隨每天的交易持續成長 | 已處理（2026-12-22 使用者決定）：`Centctrl.Api/Database/202612231100_add_index_ReportDetail_date.sql` 加 `(dataSource, transactionDate)`、`(dataSource, boardingDate)` 索引 |
| 2 | 效能 | 交易日月報以 `OUTER APPLY` 對每個交易日各查一次 `Ticket`，條件是 `createdAt`（沒有索引） | 查一個月最多掃整張車票表 31 次 | 已處理（2026-12-22 使用者決定）：先把當月的換票後新票依建立日期加總一次，再對應到每天；車票表只掃一次。每日統計的交易日期都是 00:00（本機查證），結果與舊版相同。`Ticket.createdAt` 不加索引 |
| 3 | 效能 | 月退票明細每個月份各查一次、各開一條連線 | 最多 3 次往返 | 已處理：所有月份一次查出 |
| 4 | 查詢 | 月退票明細 `SELECT refund.*, tk.extOrderNo, tk.traOrderNo` 對應車票，與退票表本身的同名欄位重複，實際回傳的是車票的值 | 退票表本身已有兩個欄位（申請時由車票帶入）；本機 13 筆兩邊都一致 | 已處理：讀退票表本身的欄位，不再對應車票表 |
| 5 | 順序 | 兩支明細只依日期排序；乘車日明細的日期都相同，交易日明細同一時間的交易順序不固定 | 每次查詢的順序可能不同 | 已處理（2026-12-22 使用者決定）：交易日明細依交易時間、列 ID；乘車日明細依出發時間、車次、列 ID。`差異_排序固定` 測試 |
| 6 | 檢核 | 請求幾乎不檢核：沒帶或格式錯誤時改查預設的期間（上個月、昨天、今年這一季），或 SQL 轉型失敗回 500；季度大於 4 時改用請求的 `startDate`、`endDate` 查任意區間 | 查到的不是使用者要的期間，畫面看不出來 | 已處理（2026-12-22 使用者決定）：依規格檢查，錯誤回 400。`差異_欄位檢核` 測試 |
| 7 | 權限 | 9 支都只要登入 | 沒有報表權限的使用者也能查 | 已處理：需要 `report.read`。`差異_沒有銷售報表讀權限` 測試 |

交易日明細對應車票時，舊版的條件是外部訂單編號、台鐵訂單號碼、票號三者相同；本機車票沒有重複的票號，13435 筆明細中對得到車票的 12624 筆都只對到一張，新版照舊。這個對應用不到車票的 `UX_Ticket_traOrderNo` 索引：它是篩選索引，排除座位狀態 6、7、8、23、24，而對應條件不限座位狀態，所以每次讀完整張 `Ticket`（926 頁），新舊版相同（2026-12-24 量測更正）。

量測（2026-12-24）：本機開發 DB（交易日明細 13435 筆、乘車日明細 8151 筆、車票 13923 筆），資料來源為鐵道元件，數字為邏輯讀取頁數（越少越好），是查詢讀到的所有表的合計。「加索引前」是在交易內移除第 1 項的兩個索引、量完還原的結果。

| 情境 | 舊版，加索引前 | 舊版，加索引後 | 新版，加索引前 | 新版，加索引後 |
|---|---|---|---|---|
| 交易日明細，2026-12-01（1412 筆） | 2042 | 2043 | 2042 | 2043 |
| 交易日明細，2026-12-10（23 筆） | 1948 | 1135 | 1948 | 1135 |
| 乘車日明細，2026-11-29（706 筆） | 550 | 551 | 550 | 551 |
| 乘車日明細，2026-12-09（13 筆） | 550 | 41 | 550 | 41 |
| 交易日月報，2026-10（31 天） | 29077 | 29077 | 1129 | 1129 |
| 交易日月報，2026-11（30 天） | 28121 | 28121 | 1095 | 1095 |

- 索引只在當天筆數少時有效：明細表的讀取量，交易日 23 筆時由 884 頁降為 71 頁，乘車日 13 筆時由 550 頁降為 41 頁。當天筆數多時（1412 筆、706 筆，約占整張表一成）SQL Server 不用索引，仍掃描整張表：索引只有資料來源與日期，其他欄位要逐筆回主表取，強制使用索引時光是明細表就要讀 4343 頁、2177 頁，比掃描多。
- 交易日月報的 `Ticket` 由每個交易日掃一次（31 天 28706 頁）降為一次（926 頁）。

其他行為差異（2026-12-22 使用者決定，各有 `差異_` 測試）：只回傳甲方規格有、前端也用到的欄位；不回傳 `rowCount`；月退票明細的字串沒有值時回 `""`。

不處理的項目：交易日季報的已繳交作業金、剩餘作業金一律是 0，是寫入月表的舊版排程寫成 0，取代那支排程時依甲方規格的公式計算；季報讀月表（每月報送台鐵的數字），不改從日表彙總（2026-12-22 使用者決定）。

## 報表匯出：ExportReport、ExportDailyReportCsv（2026-12-23）

舊版程式：`LionTech.InAPI.CENTCTRLAPI/Controllers/Report/Actions/ReportController.ExportReport.cs`、`ReportController.ExportDailyReportCsv.cs`、`Application/Services/Report/ExportReport/ExportReportService.cs`、`ReportExcelRenderer.cs`、`Application/Services/Report/ExportDailyReportCsv/ExportDailyReportCsvService.cs`、`Infrastructure/Repositories/Report/ReportRepository.cs`。新版：`Centctrl.Api/Features/Reports/`（ReportBoardingMonthlyExport、ReportBoardingQuarterlyExport、ReportRefundExport、ReportBoardingSalesCsv、ReportBoardingSalesDetailCsv、ReportTransSalesCsv、ReportTransSalesDetailCsv，共用 ReportExport、ReportExcel）。舊版一支 API 以報表種類區分，新版每種報表一支。

| # | 類型 | 問題 | 影響 | 新版的處理 |
|---|---|---|---|---|
| 1 | 寫入 | 月結匯出前先以 `InsertReportMonthBordingDataAsync` 從車票表重算該月，MERGE 寫入乘車日月表；季結匯出前同樣寫入乘車日季表 | 匯出（查詢動作）會改寫季結報表所讀的月表，也就是每月報送台鐵的數字 | 已處理（2026-12-23 使用者決定）：只讀已存的表，不寫入。`差異_不寫入月表`、`差異_不寫入季表` 測試 |
| 2 | 錯誤 | 季結匯出寫入季表的 MERGE，來源子查詢少了結尾的 `) AS agg` | 任何季度的季結匯出都回 500（測試資料實測） | 新版不寫入季表，不受影響。舊版已補上 `) AS agg`（2026-12-23 使用者要求，讓季結測試能對舊版跑；`ReportRepository.InsertReportQuarterBordingDataAsync`） |
| 3 | 資料 | 季結 F 欄（人工退票金額）取車票狀態 99、`refundedAt` 在該月的車票 `finalPrice` | 狀態 99 是人工退票審查中；核准後車票改為 8、駁回改為 5，已處理完的退票不會列入 | 已處理（2026-12-23 使用者決定）：取 `ReportManualRefund` 中核准（`processStatus = 1`）、實際退票時間在該月的實退金額。`差異_F欄取核准的人工退票` 測試 |
| 4 | 資料 | 月退票明細的「訂單編號」欄放 `holidayId`（假期編號） | 與欄名不符 | 已處理（2026-12-23 使用者決定）：放台鐵訂單號碼，2026-12-24 確認（QUESTIONS_FOR_PREV_ENGINEER Q-03）。`差異_訂單編號放台鐵訂單號碼` 測試 |
| 5 | 查詢 | 月退票明細查出該月所有處理狀態的退票，再在程式中篩選核准的 | 多讀不需要的資料 | 已處理：在 SQL 中只查核准的 |
| 6 | 格式 | CSV 以 `UTF8Encoding(true).GetBytes` 輸出，這個方法不會帶出 BOM | 程式要輸出 BOM（變數名為 utf8WithBom），實際沒有（測試實測） | 已處理：輸出 BOM。`差異_UTF8含BOM` 測試 |
| 7 | 格式 | CSV 以反射輸出查詢結果類別的全部屬性（含列 ID、資料來源、建立時間等），欄位順序依類別定義 | 欄位與台鐵規格清單不同 | 已處理（2026-12-23 使用者決定）：欄位依 Excel 清單，日期與金額格式固定，2026-12-24 確認（QUESTIONS_FOR_PREV_ENGINEER Q-04）。`差異_欄位與值的格式` 測試 |
| 8 | 權限 | 只允許 `appsettings.json` 的 `ExportReportAuth:AllowedUserIds` 清單內的員工編號 | 調整人員要改設定檔並重新部署 | 已處理：需要 `report.export`。`差異_匯出權限` 測試 |
| 9 | 檢核 | CSV 匯出沒有資料來源時當作 0（鐵道元件） | 少帶參數時查到的資料來源可能不是使用者要的 | 已處理：依規格檢查必填。`差異_欄位檢核` 測試 |

Excel 範本沿用舊版的三個檔案，複製到 `Centctrl.Api/Features/Reports/Templates/`，內嵌在組件中。範本的版面、具名範圍與舊版相同，填值方式也相同。

## 退票、換票、電子車票 7 支（2026-12-28）

RefundTicketInfo、UploadRefundDoc、CalculateRefundTicket、ConfirmRefundTicket、CalculateChangeTicket、ConfirmChangeTicket、GetETicket。

舊版程式：`LionTech.InAPI.CENTCTRLAPI/Application/Services/Tickets/`、`Infrastructure/Repositories/Tickets/` 下的同名資料夾。新版：`Centctrl.Api/Features/Tickets/`。

| # | 類型 | 問題 | 影響 | 新版的處理 |
|---|---|---|---|---|
| 1 | 部分成功 | 去回程逐張送台鐵，回程失敗時只回錯誤，不說明去程已完成；之後以去程票判斷資格，剩下的回程不能再系統退票或換票 | 回程只能人工退票 | 已處理（2026-12-28 使用者決定）：訊息寫明兩段結果，再送一次只處理剩下的。`差異_回程失敗_再送一次只退回程` 測試 |
| 2 | 結果不明 | 台鐵逾時當成失敗，不查證 | 台鐵已退票、我們仍是已取票，要人工修正 | 已處理（2026-12-28 使用者決定）：以 TRH008 查證，下次送出前先查證 |
| 3 | 資格 | 只有回程票時一律不能系統退票、換票（本機 458 位旅客） | 前端顯示可以退，送出卻失敗 | 已處理（2026-12-28 使用者決定）：看要處理的車票中最早的期限。`差異_只有回程票_可以系統退票` 測試 |
| 4 | 競態 | 先查車票再呼叫台鐵，沒有鎖；更新不檢查目前狀態 | 連按兩次會送兩次台鐵 | 已處理：applock，更新加上狀態條件 |
| 5 | 交易 | 換票更新舊票與新增新票是兩個連線，沒有交易 | 中途失敗時舊票已換票、沒有新票 | 已處理：同一個交易 |
| 6 | 檔案 | 退票證明的檔名時間只到秒，同時上傳的檔案同名而互相覆蓋（本機 6 筆多份申請的檔名都重複） | 只留下最後一份 | 已處理：檔名重複時往後找沒有用過的秒數 |
| 7 | 檔案 | 多份檔名以分號相接，`ExportTrhReportManualRefund` 當成一個檔名去開檔而失敗，當天之後的附件也不上傳；回程票的檔名帶的是去程票號 | 台鐵收不到證明文件 | 已處理（2026-12-28 使用者決定）：合併成一份 PDF，每張車票各一份、檔名帶自己的票號，舊排程不必修改。`差異_多份證明合併_每張車票各一份` 測試 |
| 8 | 安全 | 上傳檔名中的票號直接組成路徑，不檢查車票是否存在，內容只看副檔名 | 可寫到上傳目錄以外 | 已處理：檔名格式、車票與操作範圍、可讀取的 PDF 都檢查 |
| 9 | 金額 | 換票確認的雄獅、台鐵退補金額取絕對值，小計是差額 | 前端以正負判斷，退費顯示成補款 | 已處理（2026-12-28 使用者決定）：帶正負號，小計為新票價，明細加 `direction` |
| 10 | 權限 | 退票、換票的確認比對組別，試算、上傳、電子車票不檢查範圍 | 不同部門的人也能試算、下載車票 | 已處理：依 `docs/PERMISSION_PLAN.md` 的本人與同部門範圍 |
| 11 | 資料庫 | 換票兩支的 SQL 寫死資料庫名稱 `[Centctrl].[dbo]` | 測試時會讀寫開發用的 `Centctrl`，不能做新舊版對照 | 新版不寫資料庫名稱。舊版也已拿掉（2026-12-28 使用者決定，共 8 處，連線的資料庫不變，行為相同），`對照_` 測試比對電文、`Ticket` 全部欄位與回應 |
| 12 | 金額 | 換票確認的雄獅退補金額不含手續費，試算的同一個金額含手續費 | 有手續費時，試算與確認的金額不同；舊程式註解寫第一次更換的手續費固定為 0 | 新版兩支都含手續費 |

其他行為差異：回應拿掉前端沒有讀取的欄位（2026-12-28 使用者決定）；團號與線8單號的兩段以一個空格相接，與舊版相同，只有一段有值時不留多餘空格；人工退票的原因代碼要是 `SystemCodes` 中啟用的 `RefundReason`；上傳不再寫 `FilesLog`。

下載電子車票的紀錄保留（2026-12-28 使用者決定），寫在 `ApiCallLog`：`source` 為員編，成功與失敗（查無車票、沒有權限）都寫，紀錄寫不進去時不給檔案。欄位檢核不通過的請求新版不寫，舊版會寫。舊版的 `transCode` 是 `Tickets.GetETicket`，但欄位只有 10 字，實際存成 `Tickets.Ge`；新版為 `ETicket`，並在 `refType = 'Request'`、`refNo` 記需求單號。查某張需求單的新版下載紀錄用 `transCode = 'ETicket' AND refNo = <需求單號>`。
