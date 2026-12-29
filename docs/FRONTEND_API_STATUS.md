# 前端 API 改版狀態

前端 Railway 呼叫的 API 中，哪些已由 v2 取代、哪些還沒。

盤點日期 2026-12-28，依據：

| 項目 | 來源 |
|---|---|
| 前端用到的 API | `Railway/api/EXTRACT.md` 的 FunctionList（`台鐵假期_API_261202.01.xlsx`，37 支） |
| v2 已完成 | `server_repo/ApiSpec/API_LIST.md`、各規格檔的「取代舊版」、端點的 `.ReplacesLegacy(...)`（server_repo `feature/20261218_v2前端API`，`03a2a55` 之後、尚未 commit 的 G3 7 支） |
| 前端是否已改接 | `Railway/project_railway/src/api/endpoints.js` |
| 前端依據的規格 | `Railway/project_railway/src/api/contractsV2.js` 的 `SPEC_UPDATED_V2`（前端產生回應契約時，規格檔的「最後修改」） |
| 群組 | [STRANGLER_PLAN.md](STRANGLER_PLAN.md) 第 3 節 |

本文件由前後端各自更新自己的欄位：

- 後端：取代一支 API 或修改規格後，新的 v2 加進「v2 API」表並從「尚未取代」移除，「規格最後修改」照 `API_LIST.md` 更新，並更新盤點日期與 commit。
- 前端：改接 v2 或重跑 `_contracts_v2.py` 後，更新「前端依據的規格」欄，值照 `SPEC_UPDATED_V2`。

## v2 API（54 支）

取代舊版的 44 支，舊版仍留在原路徑，回應帶停用標頭（Sunset 2027-01-31）。另外 10 支是權限管理新增的，沒有舊版。

「前端依據的規格」比「規格最後修改」舊，就表示規格改過、前端還沒跟上。

| v2 | 取代舊版 | 規格最後修改 | 前端依據的規格 |
|---|---|---|---|
| `/api/v2/audit/list` | （新增） | 2026-12-15 11:29 | 2026-12-15 11:29 |
| `/api/v2/auth/login` | `/api/Common/SerpSingleSignOn` | 2026-12-14 11:56 | 2026-12-14 11:56 |
| `/api/v2/code/list` | `/api/Common/GetCodeList` | 2026-12-16 12:15 | 2026-12-16 12:15 |
| `/api/v2/dept/list` | （新增） | 2026-12-23 10:51 | 2026-12-15 11:12 |
| `/api/v2/file/get` | `/api/Common/GetFile` | 2026-12-16 16:40 | 已改接，未記錄 |
| `/api/v2/holiday/list` | `/api/Product/GetHolidayList` | 2026-12-21 15:20 | 2026-12-21 15:20 |
| `/api/v2/order/detail` | `/api/Orders/QueryOrderDetails` | 2026-12-29 14:09 | 2026-12-18 10:45 |
| `/api/v2/order/list` | `/api/Orders/QueryOrderList` | 2026-12-29 14:09 | 2026-12-16 11:34 |
| `/api/v2/permission/definitions` | （新增） | 2026-12-14 14:10 | 2026-12-14 14:10 |
| `/api/v2/permission/mine` | （新增） | 2026-12-14 14:10 | 2026-12-14 14:10 |
| `/api/v2/product/copy` | `/api/Product/CreateProductProposal`（`action=copy`） | 2026-12-21 16:51 | 2026-12-21 16:51 |
| `/api/v2/product/delete` | `/api/Product/DeleteProductProposalTemp` | 2026-12-21 16:51 | 已改接，未記錄 |
| `/api/v2/product/detail` | `/api/Product/QueryProductDetails` | 2026-12-21 15:20 | 2026-12-21 15:20 |
| `/api/v2/product/image/delete` | `/api/Product/DeleteProductImage` | 2026-12-21 16:51 | 已改接，未記錄 |
| `/api/v2/product/image/upload` | `/api/Product/UploadProductImage` | 2026-12-21 16:51 | 2026-12-21 16:51 |
| `/api/v2/product/list` | `/api/Product/QueryProductList` | 2026-12-21 15:32 | 2026-12-21 15:32 |
| `/api/v2/product/save` | `/api/Product/CreateProductProposal`（`action=temp`） | 2026-12-21 16:51 | 2026-12-21 16:51 |
| `/api/v2/product/submit` | `/api/Product/CreateProductProposal`（`action=add`） | 2026-12-21 16:51 | 2026-12-21 16:51 |
| `/api/v2/report/boarding/monthly` | `/api/Report/QueryBoardingMonthlyList` | 2026-12-23 09:33 | 2026-12-23 09:33 |
| `/api/v2/report/boarding/monthly/export` | `/api/Report/ExportReport` | 2026-12-23 11:31 | 已改接，未記錄 |
| `/api/v2/report/boarding/quarterly` | `/api/Report/QueryBoardingQuarterlyList` | 2026-12-23 09:33 | 2026-12-23 09:33 |
| `/api/v2/report/boarding/quarterly/export` | `/api/Report/ExportReport` | 2026-12-23 11:31 | 已改接，未記錄 |
| `/api/v2/report/boarding/sales` | `/api/Report/QueryBoardingSalesStatList` | 2026-12-23 09:33 | 2026-12-23 09:33 |
| `/api/v2/report/boarding/sales/csv` | `/api/Report/ExportDailyReportCsv` | 2026-12-23 11:31 | 已改接，未記錄 |
| `/api/v2/report/boarding/salesdetail` | `/api/Report/QueryBoardingSalesStatDetail` | 2026-12-23 09:33 | 2026-12-23 09:33 |
| `/api/v2/report/boarding/salesdetail/csv` | `/api/Report/ExportDailyReportCsv` | 2026-12-23 11:31 | 已改接，未記錄 |
| `/api/v2/report/refund/detail` | `/api/Report/QueryMonthlyRefundDetail` | 2026-12-23 09:33 | 2026-12-23 09:33 |
| `/api/v2/report/refund/export` | `/api/Report/ExportReport` | 2026-12-23 11:31 | 已改接，未記錄 |
| `/api/v2/report/trans/monthly` | `/api/Report/QueryMonthlySettlementList` | 2026-12-23 09:33 | 2026-12-23 09:33 |
| `/api/v2/report/trans/quarterly` | `/api/Report/QueryQuarterlySettlementList` | 2026-12-23 09:33 | 2026-12-23 09:33 |
| `/api/v2/report/trans/sales` | `/api/Report/QueryDailySettlementList` | 2026-12-23 09:33 | 2026-12-23 09:33 |
| `/api/v2/report/trans/sales/csv` | `/api/Report/ExportDailyReportCsv` | 2026-12-23 11:31 | 已改接，未記錄 |
| `/api/v2/report/trans/salesdetail` | `/api/Report/QueryDailySettlementDetail` | 2026-12-23 09:33 | 2026-12-23 09:33 |
| `/api/v2/report/trans/salesdetail/csv` | `/api/Report/ExportDailyReportCsv` | 2026-12-23 11:31 | 已改接，未記錄 |
| `/api/v2/request/bookinginfo` | `/api/Request/QueryBookingTimeAndBookedCount` | 2026-12-16 16:10 | 2026-12-16 16:10 |
| `/api/v2/request/cancel` | `/api/Request/CancelRequest` | 2026-12-18 10:26 | 已改接，未記錄 |
| `/api/v2/request/create` | `/api/Request/CreateRequest` | 2026-12-21 12:11 | 2026-12-21 12:11 |
| `/api/v2/request/detail` | `/api/Request/QueryRequestDetails` | 2026-12-29 14:09 | 2026-12-21 11:57 |
| `/api/v2/request/list` | `/api/Request/QueryRequestList` | 2026-12-29 14:09 | 2026-12-18 10:45 |
| `/api/v2/role/delete` | （新增） | 2026-12-14 14:10 | 已改接，未記錄 |
| `/api/v2/role/list` | （新增） | 2026-12-15 11:29 | 2026-12-15 11:29 |
| `/api/v2/role/save` | （新增） | 2026-12-15 11:29 | 2026-12-15 11:29 |
| `/api/v2/seat/query` | `/api/Tickets/QueryRemainSeats` | 2026-12-18 10:45 | 2026-12-18 10:45 |
| `/api/v2/station/list` | `/api/Common/GetTrainStationList` | 2026-12-16 12:15 | 2026-12-16 12:15 |
| `/api/v2/ticket/change/calc` | `/api/Tickets/CalculateChangeTicket` | 2026-12-28 17:07 | 2026-12-28 17:07 |
| `/api/v2/ticket/change/confirm` | `/api/Tickets/ConfirmChangeTicket` | 2026-12-28 17:07 | 2026-12-28 17:07 |
| `/api/v2/ticket/export` | `/api/Tickets/GetETicket` | 2026-12-28 17:07 | 已改接，未記錄 |
| `/api/v2/ticket/refund/calc` | `/api/Tickets/CalculateRefundTicket` | 2026-12-29 14:09 | 2026-12-28 17:07 |
| `/api/v2/ticket/refund/confirm` | `/api/Tickets/ConfirmRefundTicket` | 2026-12-28 17:07 | 已改接，未記錄 |
| `/api/v2/ticket/refund/info` | `/api/Tickets/RefundTicketInfo` | 2026-12-29 14:09 | 2026-12-29 13:55 |
| `/api/v2/ticket/refund/upload` | `/api/Tickets/UploadRefundDoc` | 2026-12-28 17:07 | 2026-12-28 17:07 |
| `/api/v2/user/delete` | （新增） | 2026-12-14 14:10 | 已改接，未記錄 |
| `/api/v2/user/list` | （新增） | 2026-12-15 11:12 | 2026-12-15 11:12 |
| `/api/v2/user/save` | （新增） | 2026-12-15 11:22 | 2026-12-15 11:22 |

產品提案的寫入（save、submit、copy、delete、image/upload、image/delete）要同一次改接：新版不再寫舊版的檔案紀錄 `FilesLog`，只改接其中幾支時，舊版找不到新版上傳的圖片。改接時前端要調整：`CreateProductProposal` 依 action 改呼叫 save／submit／copy、不送 `action`；save、submit、copy 帶 `Idempotency-Key`；上傳圖片的路徑改為 image/upload。

「已改接，未記錄」：`endpoints.js` 有呼叫，但 `SPEC_UPDATED_V2` 沒有這支。「未改接」：`endpoints.js` 還在呼叫舊版。

## 尚未取代

沒有。前端 FunctionList 的 37 支都已有 v2。

## 退票、換票、電子車票改接時前端要調整的地方

| API | 調整 |
|---|---|
| `/api/v2/ticket/change/confirm` | `feeDetailList` 加了 `direction`，`orderApi.js` 的 `toConfirmedLine` 改讀這個欄位（目前以順序當方向，只換回程時會標成去程） |
| `/api/v2/ticket/refund/confirm`、`/api/v2/ticket/change/confirm` | 去程成功、回程失敗時（422／`B3004` 或 503），留在原頁再送一次就會處理剩下的。離開後從訂購單明細重新進入時，明細依去程的狀態決定按鈕（`domain/refund.js` 的 `blockedBySeatStatus`、`hasRefundRecord`，`orderApi.js` 的 `changeable`），剩下的回程沒有按鈕可按；要改成任一段仍是已取票就能退、能換 |
| `/api/v2/ticket/refund/info` | 多份證明文件合併成一份，每張車票各一份，去回程會列出兩個檔名。去程與回程的退票方式可能不同，檢視頁改讀 `refundConfirmDetail[]` 每筆的 `isSystemRefund`、`tktSeatStatus`、`refundReason`、`memo`、`refundedAt`、`refundFileNames` |
| `/api/v2/ticket/export` | 不是本人或同部門時回 403；需要登入 |

## 前端回報的回應不符

前端 `Railway/STATUS.md` 記錄的 v2 回應與規格不符之處：

| API | 情形 |
|---|---|
| `/api/v2/request/list` | 部分需求單的 `applicant` 是空字串（例：申請人 `AIIT02`），規格為必有值 |
| `/api/v2/request/detail` | 部分需求單的 `oCanCrossTrain` 是 null（例：`REQ-20261211-01962`），規格為必有值 |
