# 待詢問前任後端工程師的問題

寫 v2 取代舊 API 時，遇到只有原作者知道原因的地方（程式碼與 DB 看不出為什麼這樣做、牽涉當時與台鐵或甲方的約定），經使用者確認要問的，記在這裡。問到答案後移到「已解決」，寫明答案、日期與 v2 的處理。

## 待詢問

### Q-01 送出台鐵電文前把 extTxTime 往前調 10 秒

- 舊程式：`LionTech.InAPI.CENTCTRLAPI/Infrastructure/HttpClients/Core/ApiClientHelper.cs:87-88`、`:330-367`（commit `0fef256`，2026-08-17 加入）。請求有字串欄位 `extTxTime` 時，送出前減 10 秒。註解寫「遠端 API 對 extTxTime 驗證邏輯有誤」「待遠端修正後即可移除」。
- 台鐵規格（`docs/trh_spec/TRH_API_MOCK_REF.md`）：`extTxTime`「需早於票務系統交易當下的系統時間」，TRH001 另加「不得晚於系統時間 5 分鐘以上」。
- 要問：
  1. 台鐵端的驗證錯在哪裡（例如雙方時鐘差、台鐵把相等也判為不合格）？當時台鐵回的錯誤代碼是什麼？
  2. 10 秒是怎麼決定的？
  3. 台鐵是否已修正、這個暫時解法現在是否還需要？
- v2 的影響：新的 `TrhClient` 目前沒有這個調整。v2 已用的 TRH009 沒有 `extTxTime`，不受影響。要接入有這個欄位的電文（TRH001、TRH003、TRH005 等）前需要答案。

## 已解決

### Q-02 餘座查詢的訂位人數超過 9 人

- 舊程式：`/api/Tickets/QueryRemainSeats` 的 `QueryRemainSeatsRequest.ticketCount` 沒有範圍檢查，直接轉給 TRH009（`QueryRemainSeatsService.cs:37`、`:71`）。
- 台鐵規格：TRH009 的 `ticketCount`「須為1~9之間的整數」；回應只列出可售張數不少於 `ticketCount` 的車次，不回實際剩餘張數。
- 前端：訂位人數只檢查至少 1 人（`Railway/project_railway/src/domain/seatQuery.js:64-65`）；甲方 Excel 的欄位長度是 2。
- 本機 ApiCallLog 沒有測試站的歷史資料，看不出實際查過的人數與台鐵的回應。
- 要問：
  1. 超過 9 人查詢時台鐵實際回什麼？舊版前端遇到過嗎？
  2. 業務上超過 9 人的需求單，當初打算怎麼查餘座（以 9 張查、分批查、或不查）？
- v2 的影響：`ApiSpec/Seat/SeatQuery.md` 目前規定 `ticketCount` 範圍 1～9，超過回 400。依答案決定是否修改。
- 答案（2026-12-17 使用者決定）：前端可輸入 1～99，這個人數之後從餘座查詢建立需求單時會用到；送給台鐵最多 9 張。
- v2 的處理：`ticketCount` 範圍 1～99，超出回 400、不打台鐵；超過 9 時以 9 張向台鐵查詢。差異測試 `差異_訂位人數超出1到99`、`差異_訂位人數超過9_以9張向台鐵查詢`（LEGACY_SQL_REVIEW QueryRemainSeats 第 8 項）。
