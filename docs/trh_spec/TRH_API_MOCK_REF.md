# 台鐵 TRH 介接規格（mock 用精簡版）

> 來源：`DD_CII_合作業者介接_台鐵假期_20261110.xlsx`（以 `extract_spec.py` 自動抽取，勿手改；規格更新時重跑）  
> 只保留撰寫 mock 需要的內容：加解密、共用 header、14 支 API 的 Body 欄位與其他說明、代碼表。

## 共用電文格式

- 一律 `POST {BaseUrl}{path}`，`Content-Type: application/json`
- Request：`{ "header": { transCode, extSrcId, encryptKey, iv }, "body": "<Base64(AES-GCM 密文+16 bytes tag)>" }`
- Response：`{ "header": { systemDateTime(yyyyMMddHHmmss), msgCode, msgDesc, iv }, "body": "<Base64(密文+tag)>" }`
- `msgCode == "000000"` 才成功；**不為 000000 時沒有 body**
- Response body 用 Request 的同一把 AES 金鑰 + Response header 的新 iv 加密

## 加解密規範

| 項目 | 規範 | 說明 |
|---|---|---|
| 非對稱加密 (RSA) | RSA/ECB/OAEPWithSHA-256AndMGF1Padding | 用於加密 AES 金鑰。請勿使用 PKCS1Padding。我方會提供 2048-bit 的公鑰。<br>雄獅、易遊網使用MGF1 Hash為SHA256，kkday、klook使用MGF1 Hash為SHA1。 |
| 對稱加密 (AES) | AES-256-GCM (NoPadding) | 用於加密真正的 JSON 商務資料 (body) |
| AES 金鑰長度 | 32 bytes (256 bits) | 每次 Request 必須隨機動態生成 |
| IV (初始化向量) | 12 bytes (96 bits) | 每次 Request 必須隨機動態生成 |
| GCM Tag 長度 | 128 bits (16 bytes) | 加密後的 Authentication Tag 需直接附加於密文尾部 |
| 字元編碼 | UTF-8 | 所有明文轉 Byte 陣列時，皆須強制指定 UTF-8，避免亂碼 |
| 傳輸格式 | Base64 | 所有加密後的 Byte 陣列、IV，放入 JSON 前皆須進行 Base64 編碼 |

## TRH001 旅行社傳送訂票資料

- 測試 URL：`https://210.242.36.163/tra-service-ext/trhagent/createTktOrder`


### Request 欄位說明(Body)

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `creatorIp` | 請求建立者IP | string | 30 | [必填] |  |
| `sellingWindow` | 裝置ID | string | 50 | [必填] 最長50碼英數字 |  |
| `holidayId` | 台鐵假期行程申請單號 | string | 14 | [必填] 同TRH101#holidayId，長度為14碼的純數字 |  |
| `extOrderNo` | 外部系統訂單編號 | string | 36 | [必填] 格式為小寫的UUID，相同extOrderNo會視為同一旅客訂購的同一行程套餐內的不同行程 |  |
| `extTransactionNo` | 外部系統交易序號 | string | 36 | [必填] 每次交易序號皆不可重複<br> 合作業者序號(10碼數字)+yyyymmdd+18碼流水號，共 36 碼純數字(每次交易均須不同(購票/退票/換票))<br>對應ciiTransHisNo |  |
| `extTxTime` | 外部系統交易時間 | string | 14 | [必填] yyyyMMddHHmmss，需早於票務系統交易當下的系統時間，不得晚於系統時間 5 分鐘以上 |  |
| `customerId` | 客戶證號 | string | 10 | [必填] 可為旅行社會員證號，格式為8~10碼的大小寫英數字 |  |
| `tktCnt` | 訂票張數 | number | 2 | [必填] |  |
| `schDetails` | 行程細節 | Object Array |  | 請參考 SchDetail  欄位說明，最少需填入一組 |  |

### SchDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `trnNos` | 車次清單 | string Array | 4 | 每組車次格式為1~4碼英數字，最多填入3組車次，最少一組 |  |
| `boardingDate` | 乘車日期 | string | 8 | [必填] yyyyMMdd，須落在可預售日期範圍內，不再檢核乘車日順序 |  |
| `startStaCode` | 起站代碼 | string | 4 | [必填] 固定4碼純數字 |  |
| `endStaCode` | 到站代碼 | string | 4 | [必填] 固定4碼純數字 |  |

### Response 欄位說明(Body)

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `extSrcId` | 合作業者ID | string | 10 | 同傳入的合作業者ID |  |
| `holidayId` | 台鐵假期行程申請單號 | string | 14 | 同TRH101#holidayId |  |
| `extOrderNo` | 外部系統訂單編號 | string | 36 | 同傳入的extOrderNo，格式為小寫的UUID<br>相同extOrderNo會視為同一旅客訂購的同一行程套餐內的不同行程，需將要訂購的行程一次全部傳給票務核心 |  |
| `schDetails` | 行程細節 | Object Array |  | 請參考 SchDetail  欄位說明 |  |

### SchDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `traOrderNo` | 台鐵訂單號碼 | string | 37 | 字母N+36碼UUID |  |
| `customerId` | 客戶證號 | string | 10 | 同傳入參數 |  |
| `trnNo` | 車次 | string | 4 | 車次格式為1~4碼英數字 |  |
| `trnClass` | 車種 | string | 2 | 參考代碼定義#車種代碼表 |  |
| `oriStaDepTime` | 搭乘起站出發時間 | string | 14 | yyyyMMddHHmmss |  |
| `dstStaArrTime` | 搭乘迄站抵達時間 | string | 14 | yyyyMMddHHmmss |  |
| `tktOrderStatus` | 訂單狀態 | number | 2 | 參考代碼定義#訂單狀態代碼表 |  |
| `startStaCode` | 起站代碼 | string | 4 | 固定4碼純數字 |  |
| `endStaCode` | 到站代碼 | string | 4 | 固定4碼純數字 |  |
| `payDeadline` | 訂單確認最後期限 | string | 14 | yyyyMMddHHmmss |  |
| `tktOrderSeatDetails` | 車票座位明細清單 | Object Array |  | 請參考 TktOrderSeatDetail 欄位說明 |  |

### TktOrderSeatDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `seatUUID` | 座位檔唯一值 | string | 36 | 36碼小寫UUID |  |
| `tktSeatStatus` | 車票座位狀態 | number | 2 | 參考代碼定義#座位狀態代碼表 |  |
| `carNo` | 車廂號碼 | string | 4 | 1~4碼英數字 |  |
| `seatNo` | 座號 | string | 3 | 1~3碼英數字 |  |

### 其他說明

【乘車日期檢核與 SY0042 說明】
boardingDate 乘車日期不符下列任一條件時,回覆 SY0042(乘車日期不正確):
1. 格式須為 yyyyMMdd(不可含時分秒)。
2. 須落在臺鐵假期可預售日期範圍內。預設為交易日起算第 3 天起至 3 個月內,實際範圍以臺鐵系統設定為準;當天及近 2 日之乘車日無法訂票。
3. 多段行程之乘車日期不限制先後順序,但全行程最早與最晚乘車日期之間隔不得超過 6 天。
4. 預售日期範圍查詢失敗時亦回覆 SY0042,請稍後再試或洽臺鐵窗口。

【外部系統交易序號重複(S10120)】
extTransactionNo 不可與臺鐵既有交易紀錄重複。TRH001、TRH002、TRH005、TRH007 會檢核;重複時回覆 S10120。訂票失敗的交易序號不會被記錄,可重新使用;已成功之交易請勿以相同序號重送。


## TRH002 旅行社確認訂票資料

- 測試 URL：`https://210.242.36.163/tra-service-ext/trhagent/confirmTktOrder`


### Request 欄位說明(Body)

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `creatorIp` | 請求建立者IP | string | 30 | [必填] |  |
| `sellingWindow` | 裝置ID | string | 50 | [必填] 最長50碼英數字 |  |
| `extOrderNo` | 外部系統訂單編號 | string | 36 | [必填] 格式為小寫的UUID，需與TRH001的回傳值相同，相同extOrderNo會視為同一旅客訂購的同一行程套餐內的不同行程 |  |
| `extTransactionNo` | 外部系統交易序號 | string | 36 | [必填] 每次交易序號皆不可重複<br> 合作業者序號(10碼數字)+yyyymmdd+18碼流水號(每次交易均須不同(購票/退票/換票))<br>對應ciiTransHisNo |  |
| `extTxTime` | 外部系統交易時間 | string | 14 | [必填] yyyyMMddHHmmss，需早於票務系統交易當下的系統時間 |  |
| `schDetails` | 行程細節 | Object Array |  | [必填] 資訊需與TRH001回傳內容相同，數量也需相同，請參考 SchDetail  欄位說明 |  |

### SchDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `traOrderNo` | 台鐵訂單號碼 | string | 37 | [必填] 字母N+36碼UUID |  |
| `seatDetails` | 座位資訊細節 | Object Array |  | 數量請參考 SeatDetail  欄位說明 |  |

### SeatDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `seatUUID` | 座位檔唯一值 | string | 36 | [必填] 36碼小寫UUID |  |
| `psgrType` | 身分票種 | number | 2 | [必填] 參考代碼定義#身分票種代碼表，只允許填入1~5的數字 |  |

### Response 欄位說明(Body)

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `extSrcId` | 合作業者ID | string | 10 | 同傳入的合作業者ID |  |
| `holidayId` | 台鐵假期行程申請單號 | string | 14 | 同TRH001的回傳值，長度為14碼的純數字 |  |
| `extOrderNo` | 外部系統訂單編號 | string | 36 | 同傳入的extOrderNo，格式為小寫的UUID |  |
| `extTransactionNo` | 外部系統交易序號 | string | 36 | 同傳入的extTransactionNo |  |
| `traTransactionNo` | 台鐵交易序號 | string | 36 | 36碼小寫UUID<br>對應pkCiiTransHis |  |
| `schDetails` | 行程細節 | Object Array |  | 請參考 SchDetail  欄位說明 |  |

### SchDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `traOrderNo` | 台鐵訂單號碼 | string | 37 | 字母N+36碼UUID |  |
| `customerId` | 客戶證號 | string | 10 | 可為旅行社會員證號，格式為8~10碼的大小寫英數字，內容同TRH001的傳入數值 |  |
| `trnNo` | 車次 | string | 4 | 車次格式為1~4碼英數字 |  |
| `trnClass` | 車種 | string | 2 | 參考代碼定義#車種代碼表 |  |
| `oriStaDepTime` | 搭乘起站出發時間 | string | 14 | yyyyMMddHHmmss |  |
| `dstStaArrTime` | 搭乘迄站抵達時間 | string | 14 | yyyyMMddHHmmss |  |
| `tktOrderStatus` | 訂單狀態 | number | 2 | 參考代碼定義#訂單狀態代碼表 |  |
| `startStaCode` | 起站代碼 | string | 4 | 固定4碼純數字 |  |
| `endStaCode` | 到站代碼 | string | 4 | 固定4碼純數字 |  |
| `refundDeadline` | 一般退票截止時間 | string | 14 | yyyyMMddHHmmss<br>最晚完成TRH005的時間 |  |
| `exchangeDeadline` | 更換身分票種截止時間 | string | 14 | yyyyMMddHHmmss<br>最晚完成TRH007的時間 |  |
| `tktOrderSeatDetails` | 車票座位明細清單 | Object Array |  | 請參考 TktOrderSeatDetail 欄位說明 |  |

### TktOrderSeatDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `seatUUID` | 座位檔唯一值 | string | 36 | 36碼小寫UUID |  |
| `tktSeatStatus` | 車票座位狀態 | number | 2 | 參考代碼定義#座位狀態代碼表 |  |
| `carNo` | 車廂號碼 | string | 4 | 1~4碼英數字 |  |
| `seatNo` | 座號 | string | 3 | 1~3碼英數字 |  |
| `psgrType` | 身分票種 | number | 2 | 參考代碼定義#身分票種代碼表 |  |
| `tktPrice` | 交易票價 | number | 5 | 最多5碼數字 |  |
| `equivalentPrice` | 原票價 | number | 5 | 原始票價、無折扣台鐵假期折扣，最多5碼數字 |  |
| `tktNo` | 票號 | string | 15 | 15碼大寫英數字 |  |
| `carbonEmission` | 碳排放公斤數 | string | 6 | "XXX.YY kg"，注意kg前有空格 |  |
| `qrCode` | QRCode | string | 130 | 最長為130碼的大小寫英數字 |  |

### 其他說明


## TRH003 旅行社確認前取消訂票

- 測試 URL：`https://210.242.36.163/tra-service-ext/trhagent/cancelTktOrder`


### Request 欄位說明(Body)

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `creatorIp` | 請求建立者IP | string | 30 | [必填] |  |
| `sellingWindow` | 裝置ID | string | 50 | [必填] 最長50碼英數字 |  |
| `extOrderNo` | 外部系統訂單編號 | string | 36 | [必填] 格式為小寫的UUID，需與TRH001的回傳值相同 |  |
| `extTransactionNo` | 外部系統交易序號 | string | 36 | [必填] 每次交易序號皆不可重複<br>合作業者序號(10碼數字)+yyyymmdd+18碼流水號(每次交易均須不同(購票/退票/換票))<br>對應ciiTransHisNo |  |
| `extTxTime` | 外部系統交易時間 | string | 14 | [必填] yyyyMMddHHmmss，需早於票務系統交易當下的系統時間 |  |
| `schDetails` | 行程細節 | Object Array |  | [必填]  請參考 SchDetail  欄位說明，需傳入TRH001回傳的所有台鐵訂單號碼 |  |

### SchDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `traOrderNo` | 台鐵訂單號碼 | string | 37 | [必填] 字母N+36碼UUID |  |

### Response 欄位說明(Body)

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `extSrcId` | 合作業者ID | string | 10 | 同傳入的合作業者ID |  |
| `holidayId` | 台鐵假期行程申請單號 | string | 14 | 同TRH001的回傳值，長度為14碼的純數字 |  |
| `extOrderNo` | 外部系統訂單編號 | string | 36 | 同傳入的extOrderNo，格式為小寫的UUID |  |
| `schDetails` | 行程細節 | Object Array |  | 請參考 SchDetail  欄位說明 |  |

### SchDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `traOrderNo` | 台鐵訂單號碼 | string | 37 | 同傳入值，字母N+36碼UUID |  |
| `customerId` | 客戶證號 | string | 10 | 可為旅行社會員證號，格式為8~10碼的大小寫英數字，內容同TRH001的傳入數值 |  |
| `trnNo` | 車次 | string | 4 | 車次格式為1~4碼英數字 |  |
| `oriStaDepTime` | 搭乘起站出發時間 | string | 14 | yyyyMMddHHmmss |  |
| `dstStaArrTime` | 搭乘迄站抵達時間 | string | 14 | yyyyMMddHHmmss |  |
| `tktOrderStatus` | 訂單狀態 | number | 2 | 參考代碼定義#訂單狀態代碼表 |  |
| `startStaCode` | 起站代碼 | string | 4 | 固定4碼純數字 |  |
| `endStaCode` | 到站代碼 | string | 4 | 固定4碼純數字 |  |
| `tktOrderSeatDetails` | 車票座位明細清單 | Object Array |  | 本次取消的訂單資訊，請參考 TktOrderSeatDetail 欄位說明 |  |

### TktOrderSeatDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `seatUUID` | 座位檔唯一值 | string | 36 | 36碼小寫UUID |  |
| `tktSeatStatus` | 車票座位狀態 | number | 2 | 參考代碼定義#座位狀態代碼表 |  |
| `carNo` | 車廂號碼 | string | 4 | 1~4碼英數字 |  |
| `seatNo` | 座號 | string | 3 | 1~3碼英數字 |  |

### 其他說明


## TRH004 旅行社傳送退票試算

- 測試 URL：`https://210.242.36.163/tra-service-ext/trhagent/refundTicketCalcOnly`


### Request 欄位說明(Body)

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `creatorIp` | 請求建立者IP | string | 30 | [必填] |  |
| `sellingWindow` | 裝置ID | string | 50 | [必填] 最長50碼英數字 |  |
| `extOrderNo` | 外部系統訂單編號 | string | 36 | [必填] 格式為小寫的UUID，需與TRH001的回傳值相同 |  |
| `schDetails` | 行程細節 | Object Array |  | [必填]  請參考 SchDetail  欄位說明，需傳入TRH002回傳的訂單資訊，每個台鐵訂單的退票座位數需相同 |  |

### SchDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `traOrderNo` | 台鐵訂單號碼 | string | 37 | [必填] 字母N+36碼UUID |  |
| `refundSeatDetailParams` | 退票車票座位清單 | Object Array |  | [必填] 參考 TktRefundSeatDetailParam欄位說明 |  |

### TktRefundSeatDetailParam 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `seatUUID` | 座位檔唯一值 | string | 36 | [必填] 36碼小寫UUID，同TRH001的回傳值 |  |
| `tktNo` | 票號 | string | 15 | [必填] 同TRH002的回傳值，15碼大寫英數字 |  |

### Response 欄位說明(Body)

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `extSrcId` | 合作業者ID | string | 10 | 同傳入的合作業者ID |  |
| `holidayId` | 台鐵假期行程申請單號 | string | 14 | 同TRH001的回傳值，長度為14碼的純數字 |  |
| `extOrderNo` | 外部系統訂單編號 | string | 36 | 同傳入的extOrderNo，格式為小寫的UUID |  |
| `schDetails` | 行程細節 | Object Array |  | 行程資訊與傳入參數相同，請參考 SchDetail  欄位說明 |  |

### SchDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `traOrderNo` | 台鐵訂單號碼 | string | 37 | 同傳入值，字母N+36碼UUID |  |
| `customerId` | 客戶證號 | string | 10 | 可為旅行社會員證號，格式為8~10碼的大小寫英數字，內容同TRH001的傳入數值 |  |
| `trnNo` | 車次 | string | 4 | 車次格式為1~4碼英數字 |  |
| `oriStaDepTime` | 搭乘起站出發時間 | string | 14 | yyyyMMddHHmmss |  |
| `dstStaArrTime` | 搭乘迄站抵達時間 | string | 14 | yyyyMMddHHmmss |  |
| `tktOrderStatus` | 訂單狀態 | number | 2 | 參考代碼定義#訂單狀態代碼表 |  |
| `startStaCode` | 起站代碼 | string | 4 | 固定4碼純數字 |  |
| `endStaCode` | 到站代碼 | string | 4 | 固定4碼純數字 |  |
| `seatDetails` | 座位清單 | Object Array |  | 本次退票的車票資訊，參考 TktRefundSeatDetail欄位說明 |  |

### TktRefundSeatDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `seatUUID` | 座位檔唯一值 | string | 36 | 36碼小寫UUID |  |
| `tktSeatStatus` | 車票座位狀態 | number | 2 | 參考代碼定義#座位狀態代碼表 |  |
| `refdReason` | 退票原因代碼 | number | 5 | 參考代碼定義#退票原因代碼表 |  |
| `refdRemark` | 退票原因描述及備註 | string | 300 | 最多300字，可能包含中文 |  |
| `refundFee` | 手續費 | number | 5 | 5碼數字 |  |
| `carNo` | 車廂號碼 | string | 4 | 1~4碼英數字 |  |
| `seatNo` | 座號 | string | 3 | 1~3碼英數字 |  |
| `psgrType` | 身分票種 | number | 2 | 參考代碼定義#身分票種代碼表 |  |
| `refundTktPrice` | 應退金額 | number | 5 | 5碼數字 |  |
| `finalPrice` | 實退金額 | number | 5 | 5碼數字<br>finalPrice = refundTktPrice - refundFee |  |

### 其他說明


## TRH005 旅行社傳送退票確認

- 測試 URL：`https://210.242.36.163/tra-service-ext/trhagent/refundTicketConfirm`


### Request 欄位說明(Body)

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `creatorIp` | 請求建立者IP | string | 30 | [必填] |  |
| `sellingWindow` | 裝置ID | string | 50 | [必填] 最長50碼英數字 |  |
| `extOrderNo` | 外部系統訂單編號 | string | 36 | [必填] 格式為小寫的UUID，需與TRH001的回傳值相同 |  |
| `extTransactionNo` | 外部系統交易序號 | string | 36 | [必填] 每次交易序號皆不可重複<br>合作業者序號(10碼數字)+yyyymmdd+18碼流水號(每次交易均須不同(購票/退票/換票))<br>對應ciiTransHisNo |  |
| `extTxTime` | 外部系統交易時間 | string | 14 | [必填] yyyyMMddHHmmss，需早於票務系統交易當下的系統時間 |  |
| `schDetails` | 行程細節 | Object Array |  | [必填]  請參考 SchDetail  欄位說明，需傳入TRH002回傳的訂單資訊，每個台鐵訂單的退票座位數需相同 |  |

### SchDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `traOrderNo` | 台鐵訂單號碼 | string | 37 | [必填] 字母N+36碼UUID |  |
| `refundSeatDetailParams` | 退票車票座位清單 | Object Array |  | [必填] 參考 TktRefundSeatDetailParam欄位說明 |  |

### TktRefundSeatDetailParam 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `seatUUID` | 座位檔唯一值 | string | 36 | [必填] 36碼小寫UUID，同TRH001的回傳值 |  |
| `tktNo` | 票號 | string | 15 | [必填] 同TRH002的回傳值，15碼大寫英數字 |  |

### Response 欄位說明(Body)

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `extSrcId` | 合作業者ID | string | 10 | 同傳入的合作業者ID |  |
| `holidayId` | 台鐵假期行程申請單號 | string | 14 | 同TRH001的回傳值，長度為14碼的純數字 |  |
| `extOrderNo` | 外部系統訂單編號 | string | 36 | 同傳入的extOrderNo，格式為小寫的UUID |  |
| `extTransactionNo` | 外部系統交易序號 | string | 36 | 同傳入的extTransactionNo |  |
| `traTransactionNo` | 台鐵交易序號 | string | 36 | 36碼小寫UUID<br>對應pkCiiTransHis |  |
| `schDetails` | 行程細節 | Object Array |  | 行程資訊與傳入參數相同，請參考 SchDetail  欄位說明 |  |

### SchDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `traOrderNo` | 台鐵訂單號碼 | string | 37 | 同傳入值，字母N+36碼UUID |  |
| `customerId` | 客戶證號 | string | 10 | 可為旅行社會員證號，格式為8~10碼的大小寫英數字，內容同TRH001的傳入數值 |  |
| `trnNo` | 車次 | string | 4 | 車次格式為1~4碼英數字 |  |
| `oriStaDepTime` | 搭乘起站出發時間 | string | 14 | yyyyMMddHHmmss |  |
| `dstStaArrTime` | 搭乘迄站抵達時間 | string | 14 | yyyyMMddHHmmss |  |
| `tktOrderStatus` | 訂單狀態 | number | 2 | 參考代碼定義#訂單狀態代碼表 |  |
| `startStaCode` | 起站代碼 | string | 4 | 固定4碼純數字 |  |
| `endStaCode` | 到站代碼 | string | 4 | 固定4碼純數字 |  |
| `seatDetails` | 座位清單 | Object Array |  | 本次退票的車票資訊，參考 TktRefundSeatDetail欄位說明 |  |

### TktRefundSeatDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `seatUUID` | 座位檔唯一值 | string | 36 | 36碼小寫UUID |  |
| `tktSeatStatus` | 車票座位狀態 | number | 2 | 參考代碼定義#座位狀態代碼表 |  |
| `refdReason` | 退票原因代碼 | number | 5 | 參考代碼定義#退票原因代碼表 |  |
| `refdRemark` | 退票原因描述及備註 | string | 300 | 最多300字，可能包含中文 |  |
| `refundFee` | 手續費 | number | 5 | 5碼數字 |  |
| `carNo` | 車廂號碼 | string | 4 | 1~4碼英數字 |  |
| `seatNo` | 座號 | string | 3 | 1~3碼英數字 |  |
| `psgrType` | 身分票種 | number | 2 | 參考代碼定義#身分票種代碼表 |  |
| `refundTktPrice` | 應退金額 | number | 5 | 5碼數字 |  |
| `finalPrice` | 實退金額 | number | 5 | 5碼數字<br>finalPrice = refundTktPrice - refundFee |  |

### 其他說明


## TRH006 旅行社傳送更換票種試算

- 測試 URL：`https://210.242.36.163/tra-service-ext/trhagent/exchangeTicketCalcOnly`


### Request 欄位說明(Body)

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `creatorIp` | 請求建立者IP | string | 30 | [必填] |  |
| `sellingWindow` | 裝置ID | string | 50 | [必填] 最長50碼英數字 |  |
| `extOrderNo` | 外部系統訂單編號 | string | 36 | [必填] 格式為小寫的UUID，需與TRH001的回傳值相同 |  |
| `schDetails` | 行程細節 | Object Array |  | [必填]  請參考 SchDetail  欄位說明，需傳入TRH002回傳的訂單資訊，每個台鐵訂單的換票座位數需相同 |  |

### SchDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `traOrderNo` | 台鐵訂單號碼 | string | 37 | [必填] 字母N+36碼UUID |  |
| `exchangeSeatDetailParams` | 換票車票座位清單 | Object Array |  | [必填]  參考 TktExchangeSeatDetailParam欄位說明 |  |

### TktExchangeSeatDetailParam 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `seatUUID` | 座位檔唯一值 | string | 36 | [必填] 36碼小寫UUID，同TRH001的回傳值 |  |
| `tktNo` | 票號 | string | 15 | [必填] 同TRH002的回傳值，15碼大寫英數字 |  |
| `psgrType` | 換票後身分票種 | number | 2 | [必填] 參考代碼定義#身分票種代碼表，只允許填入1~5的數字 |  |

### Response 欄位說明(Body)

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `extSrcId` | 合作業者ID | string | 10 | 同傳入的合作業者ID |  |
| `holidayId` | 台鐵假期行程申請單號 | string | 14 | 同TRH001的回傳值，長度為14碼的純數字 |  |
| `extOrderNo` | 外部系統訂單編號 | string | 36 | 同傳入的extOrderNo，格式為小寫的UUID |  |
| `schDetails` | 行程細節 | Object Array |  | 行程資訊與傳入參數相同，請參考 SchDetail  欄位說明 |  |

### SchDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `traOrderNo` | 台鐵訂單號碼 | string | 37 | 同傳入值，字母N+36碼UUID |  |
| `customerId` | 客戶證號 | string | 10 | 可為旅行社會員證號，格式為8~10碼的大小寫英數字，內容同TRH001的傳入數值 |  |
| `trnNo` | 車次 | string | 4 | 車次格式為1~4碼英數字 |  |
| `oriStaDepTime` | 搭乘起站出發時間 | string | 14 | yyyyMMddHHmmss |  |
| `dstStaArrTime` | 搭乘迄站抵達時間 | string | 14 | yyyyMMddHHmmss |  |
| `tktOrderStatus` | 訂單狀態 | number | 2 | 參考代碼定義#訂單狀態代碼表 |  |
| `startStaCode` | 起站代碼 | string | 4 | 固定4碼純數字 |  |
| `endStaCode` | 到站代碼 | string | 4 | 固定4碼純數字 |  |
| `seatDetails` | 車票座位明細清單 | Object Array |  | 請參考 TktExchangeSeatDetail 欄位說明 (只回傳當次有換票種車票資訊) |  |

### TktExchangeSeatDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `seatUUID` | 座位檔唯一值 | string | 36 | 36碼小寫UUID |  |
| `tktSeatStatus` | 車票座位狀態 | number | 2 | 參考代碼定義#座位狀態代碼表 |  |
| `carNo` | 車廂號碼 | string | 4 | 1~4碼英數字 |  |
| `seatNo` | 座號 | string | 3 | 1~3碼英數字 |  |
| `psgrType` | 換票後身分票種 | number | 2 | 參考代碼定義#身分票種代碼表 |  |
| `tktPrice` | 換票後交易票價 | number | 5 | 5碼數字 |  |
| `equivalentPrice` | 換票後原票價 | number | 5 | 5碼數字 |  |
| `psgrTypeO` | 換票前身分票種 | number | 2 | 參考代碼定義#身分票種代碼表 |  |
| `tktPriceO` | 換票前交易票價 | number | 5 | 5碼數字 |  |
| `equivalentPriceO` | 換票前原票價 | number | 5 | 5碼數字 |  |
| `diffTktPrice` | 換票前後交易票價差額 | number | 5 | 5碼數字<br>換票後交易票價扣除換票前交易票價 |  |
| `changeFee` | 換票手續費 | number | 5 | 5碼數字<br>以換票前原票價做為計算基準，目前只允許一次換票因此均為0元 |  |
| `finalPrice` | 實際退補金額 | number | 5 | 5碼數字<br>diffTktPrice+changeFee <br>正向表示需要加收款項、負向表示退費 |  |

### 其他說明


## TRH007 旅行社傳送更換票種確認

- 測試 URL：`https://210.242.36.163/tra-service-ext/trhagent/exchangeTicketConfirm`


### Request 欄位說明(Body)

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `creatorIp` | 請求建立者IP | string | 30 | [必填] |  |
| `sellingWindow` | 裝置ID | string | 50 | [必填] 最長50碼英數字 |  |
| `extOrderNo` | 外部系統訂單編號 | string | 36 | [必填] 格式為小寫的UUID，需與TRH001的回傳值相同 |  |
| `extTransactionNo` | 外部系統交易序號 | string | 36 | [必填] 每次交易序號皆不可重複<br>合作業者序號(10碼數字)+yyyymmdd+18碼流水號(每次交易均須不同(購票/退票/換票))<br>對應ciiTransHisNo |  |
| `extTxTime` | 外部系統交易時間 | string | 14 | [必填] yyyyMMddHHmmss，需早於票務系統交易當下的系統時間 |  |
| `schDetails` | 行程細節 | Object Array |  | [必填]  請參考 SchDetail  欄位說明，需傳入TRH002回傳的訂單資訊，每個台鐵訂單的換票座位數需相同 |  |

### SchDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `traOrderNo` | 台鐵訂單號碼 | string | 37 | [必填] 字母N+36碼UUID |  |
| `exchangeSeatDetailParams` | 換票車票座位清單 | Object Array |  | [必填]  參考 TktExchangeSeatDetailParam欄位說明 |  |

### TktExchangeSeatDetailParam 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `seatUUID` | 座位檔唯一值 | string | 36 | [必填] 36碼小寫UUID，同TRH001的回傳值 |  |
| `tktNo` | 票號 | string | 15 | [必填] 同TRH002的回傳值，15碼大寫英數字 |  |
| `psgrType` | 換票後身分票種 | number | 2 | [必填] 參考代碼定義#身分票種代碼表，只允許填入1~5的數字 |  |

### Response 欄位說明(Body)

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `extSrcId` | 合作業者ID | string | 10 | 同傳入的合作業者ID |  |
| `holidayId` | 台鐵假期行程申請單號 | string | 14 | 同TRH001的回傳值，長度為14碼的純數字 |  |
| `extOrderNo` | 外部系統訂單編號 | string | 36 | 同傳入的extOrderNo，格式為小寫的UUID |  |
| `extTransactionNo` | 外部系統交易序號 | string | 36 | 同傳入的extTransactionNo |  |
| `traTransactionNo` | 台鐵交易序號 | string | 36 | 36碼小寫UUID<br>對應pkCiiTransHis |  |
| `schDetails` | 行程細節 | Object Array |  | 行程資訊與傳入參數相同，請參考 SchDetail  欄位說明 |  |

### SchDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `traOrderNo` | 台鐵訂單號碼 | string | 37 | 同傳入值，字母N+36碼UUID |  |
| `customerId` | 客戶證號 | string | 10 | 可為旅行社會員證號，格式為8~10碼的大小寫英數字，內容同TRH001的傳入數值 |  |
| `trnNo` | 車次 | string | 4 | 車次格式為1~4碼英數字 |  |
| `oriStaDepTime` | 搭乘起站出發時間 | string | 14 | yyyyMMddHHmmss |  |
| `dstStaArrTime` | 搭乘迄站抵達時間 | string | 14 | yyyyMMddHHmmss |  |
| `tktOrderStatus` | 訂單狀態 | number | 2 | 參考代碼定義#訂單狀態代碼表 |  |
| `startStaCode` | 起站代碼 | string | 4 | 固定4碼純數字 |  |
| `endStaCode` | 到站代碼 | string | 4 | 固定4碼純數字 |  |
| `seatDetails` | 車票座位明細清單 | Object Array |  | 請參考 TktExchangeSeatDetail 欄位說明 (只回傳當次有換票種車票資訊) |  |

### TktExchangeSeatDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `seatUUID` | 座位檔唯一值 | string | 36 | 36碼小寫UUID |  |
| `tktSeatStatus` | 車票座位狀態 | number | 2 | 參考代碼定義#座位狀態代碼表 |  |
| `carNo` | 車廂號碼 | string | 4 | 1~4碼英數字 |  |
| `seatNo` | 座號 | string | 3 | 1~3碼英數字 |  |
| `psgrType` | 換票後身分票種 | number | 2 | 參考代碼定義#身分票種代碼表 |  |
| `tktPrice` | 換票後交易票價 | number | 5 | 5碼數字 |  |
| `equivalentPrice` | 換票後原票價 | number | 5 | 5碼數字 |  |
| `psgrTypeO` | 換票前身分票種 | number | 2 | 參考代碼定義#身分票種代碼表 |  |
| `tktPriceO` | 換票前交易票價 | number | 5 | 5碼數字 |  |
| `equivalentPriceO` | 換票前原票價 | number | 5 | 5碼數字 |  |
| `diffTktPrice` | 換票前後交易票價差額 | number | 5 | 5碼數字<br>換票後交易票價扣除換票前交易票價 |  |
| `changeFee` | 換票手續費 | number | 5 | 5碼數字<br>以換票前原票價做為計算基準，目前只允許一次換票因此均為0元 |  |
| `finalPrice` | 實際退補金額 | number | 5 | 5碼數字<br>diffTktPrice+changeFee <br>正向表示需要加收款項、負向表示退費 |  |
| `tktNo` | 換票後票號 | string | 15 | 15碼大寫英數字 |  |
| `carbonEmission` | 換票後碳排放公斤數 | string | 6 | "XXX.YY kg"，注意kg前有空格 |  |
| `qrCode` | 換票後QRCode | string | 130 | 最長為130碼的大小寫英數字 |  |

### 其他說明


## TRH008 旅行社查詢訂單資料

- 測試 URL：`https://210.242.36.163/tra-service-ext/trhagent/queryTktOrder`


### Request 欄位說明(Body)

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `creatorIp` | 請求建立者IP | string | 30 | [必填] |  |
| `sellingWindow` | 裝置ID | string | 50 | [必填] 最長50碼英數字 |  |
| `extOrderNo` | 外部系統訂單編號 | string | 36 | [必填] 格式為小寫的UUID，需與TRH001的回傳值相同 |  |

### Response 欄位說明(Body)

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `extSrcId` | 合作業者ID | string | 10 | 同傳入的合作業者ID |  |
| `holidayId` | 台鐵假期行程申請單號 | string | 14 | 同TRH001的回傳值，長度為14碼的純數字 |  |
| `extOrderNo` | 外部系統訂單編號 | string | 36 | 同傳入的extOrderNo，格式為小寫的UUID |  |
| `extTransactionNo` | 外部系統交易序號 | string | 36 | 回傳該筆訂單最新一次的操作交易序號，格式為合作業者ID+yyyymmdd+18碼流水號(每次交易均須不同(購票/退票/換票)) |  |
| `traTransactionNo` | 台鐵交易序號 | string | 36 | 回傳該筆訂單最新一次的操作交易序號，格式為36碼小寫UUID<br>等同pkCiiTransHis |  |
| `schDetails` | 行程細節 | Object Array |  | 請參考 SchDetail  欄位說明 |  |

### SchDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `traOrderNo` | 台鐵訂單號碼 | string | 37 | 同傳入值，字母N+36碼UUID |  |
| `customerId` | 客戶證號 | string | 10 | 可為旅行社會員證號 |  |
| `trnNo` | 車次 | string | 4 | 車次最多4碼 |  |
| `trnClass` | 車種 | string | 2 | 參考代碼定義#車種代碼表 |  |
| `oriStaDepTime` | 搭乘起站出發時間 | string | 14 | yyyyMMddHHmmss |  |
| `dstStaArrTime` | 搭乘迄站抵達時間 | string | 14 | yyyyMMddHHmmss |  |
| `tktOrderStatus` | 訂單狀態 | number | 2 | 參考代碼定義#訂單狀態代碼表 |  |
| `startStaCode` | 起站代碼 | string | 4 | 固定4碼純數字 |  |
| `endStaCode` | 到站代碼 | string | 4 | 固定4碼純數字 |  |
| `refundDeadline` | 一般退票截止時間 | string | 14 | yyyyMMddHHmmss<br>最晚完成TRH005的時間 |  |
| `exchangeDeadline` | 更換身分票種截止時間 | string | 14 | yyyyMMddHHmmss<br>最晚完成TRH007的時間 |  |
| `tktOrderSeatDetails` | 車票座位明細清單 | Object Array |  | 請參考 TktOrderSeatDetail 欄位說明 |  |

### TktOrderSeatDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `seatUUID` | 座位檔唯一值 | string | 36 | 36碼小寫UUID |  |
| `tktSeatStatus` | 車票座位狀態 | number | 2 | 參考代碼定義#座位狀態代碼表 |  |
| `carNo` | 車廂號碼 | string | 4 | 1~4碼英數字 |  |
| `seatNo` | 座號 | string | 3 | 1~3碼英數字 |  |
| `psgrType` | 身分票種 | number | 2 | 參考代碼定義#身分票種代碼表 |  |
| `tktPrice` | 交易票價 | number | 5 | 5碼數字 |  |
| `equivalentPrice` | 原票價 | number | 5 | 5碼數字 |  |
| `tktNo` | 票號 | string | 15 | 15碼大寫英數字 |  |
| `originalPsgrType` | 最新一次換票前身分票種 | number | 2 | 參考代碼定義#身分票種代碼表 |  |
| `exchangeTime` | 最新一次換票時間 | string | 14 | yyyyMMddHHmmss |  |
| `refundTime` | 退票時間 | string | 14 | yyyyMMddHHmmss |  |
| `refundAmount` | 退票金額 | number | 5 | 5碼數字 |  |
| `refundFee` | 退票手續費 | number | 5 | 5碼數字 |  |
| `actualRefundAmount` | 實退金額 | number | 5 | 5碼數字 |  |
| `carbonEmission` | 碳排放公斤數 | string | 6 | "XXX.YY kg"，注意kg前有空格 |  |
| `qrCode` | QRCode | string | 130 | 最長為130碼的大小寫英數字 |  |

### 其他說明


## TRH009 旅行社查詢餘座資料

- 測試 URL：`https://210.242.36.163/tra-service-ext/trhagent/queryAvailableSeat`


### Request 欄位說明(Body)

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `creatorIp` | 請求建立者IP | string | 30 | [必填] |  |
| `sellingWindow` | 裝置ID | string | 50 | [必填] 最長50碼英數字 |  |
| `boardingDate` | 乘車日期 | string | 8 | 不可為過去時間，格式為yyyyMMdd |  |
| `startStaCode` | 起站代碼 | string | 4 | [必填] 固定4碼純數字 |  |
| `endStaCode` | 到站代碼 | string | 4 | [必填] 固定4碼純數字 |  |
| `ticketCount` | 餘座查詢張數 | number | 2 | [必填] 須為1~9之間的整數 |  |
| `qryTimeMode` | 時間區間查詢方式 | number | 1 | [必填]  0:出發、1:抵達 |  |
| `startDateTime` | 依出發/抵達時間查詢開始時間 | string | 14 | [必填] 查詢時間區間不可超過8小時，時間須為未來時間，格式為：yyyyMMddHHmmss |  |
| `endDateTime` | 依出發/抵達時間查詢結束時間 | string | 14 | [必填] 查詢時間區間不可超過8小時，時間須為未來時間，格式為：yyyyMMddHHmmss |  |

### Response 欄位說明(Body)

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `avalSeatDetails` | 餘座清單 | Object Array |  | 參考 AvalSeatDetail欄位說明，清單為空時，表示查詢條件內車次的可售張數都小於預計訂票的張數 |  |

### AvalSeatDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `trnDate` | 列車始發站發車日期 | string | 8 | yyyyMMdd |  |
| `trnNo` | 車次 | string | 4 | 車次格式為1~4碼英數字 |  |
| `oriStaDepTime` | 搭乘起站出發日期時間 | string | 14 | yyyyMMddHHmmss |  |
| `dstStaArrTime` | 搭乘迄站抵達日期時間 | string | 14 | yyyyMMddHHmmss |  |
| `seatOriStaCode` | 空位起站車站代碼 | string | 4 | 同傳入參數的起站 |  |
| `seatDstStaCode` | 空位迄站車站代碼 | string | 4 | 同傳入參數的迄站 |  |

### 其他說明


## TRH101 旅行社傳入行程資料

- 測試 URL：`https://210.242.36.163/tra-service-ext/trhagent/createHoliday4Agency`


### Request 欄位說明(Body)

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `holidayScheduleDetail` | 臺鐵假期行程詳細資料 | Object |  | 參考 holidayScheduleDetail 欄位說明<br>所有 "EnUs 英文" 欄位若未填寫完整，則不會於英文版網站上架 |  |

### holidayScheduleDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `holidayId` | 申請單號 | string | 14 | 若傳入既有申請單號，用於修改原申請單所有內容 (僅能修改 "草稿/退回" 狀態申請單) | 20260428000001 |
| `holidayOrigId` | 旅行社產品編號 | string | 15 | 旅行社自行定義的產品編號<br>[必填] |  |
| `holidayType` | 旅遊類型 | string | 1 | 參考代碼定義#旅遊類型代碼表<br>[必填] | 3 |
| `holidayTheme` | 旅遊主題列表 | string Array | 2 | 參考代碼定義#旅遊主題代碼表<br>[必填] | "02","04","09","20" |
| `city` | 目的地 | string | 5 | 參考代碼定義#縣市代碼表<br>[必填] | 10010 |
| `theme` | 主題 | string | 300 | [必填] | 嘉義-福森號觀光列車 \| 阿里山火車 |
| `themeEnUs` | 主題-英文 | string | 300 |  | Chiayi-Formosensis \| Alishan Forest Railway |
| `pics` | 主題圖片檔名清單 | string Array |  | 由 SFTP 上傳至 req 路徑下<br>最多 5 張圖片檔名，限 JPG、PNG、GIF<br>解析度 1511*850 (16:9) 以上，1MB 以內<br>[上架入口網時必填] |  |
| `departDateS` | 活動日期起 | string | 14 | yyyyMMddHHmmss<br>[必填] | 20260104000000 |
| `departDateE` | 活動日期迄 | string | 14 | yyyyMMddHHmmss | 20260727235959 |
| `publishDateS` | 上架日期起 | string | 14 | yyyyMMddHHmmss<br>[必填] | 20251204000000 |
| `publishDateE` | 上架日期迄 | string | 14 | yyyyMMddHHmmss<br>[必填] | 20260727235959 |
| `isPublish` | 是否上架入口網 | boolean |  | true：上架　false：不上架<br>[必填] | true |
| `isFeatured` | 是否為精選行程 | boolean |  | true：是　false：否<br>精選行程會放在 "精選優惠" 頁面，一旅行社上架期間最多僅接受十筆精選行程 | true |
| `intro` | 簡介 | string | 1000 | [上架入口網時必填] | 福森號結合了阿里山豐富的鐵道歷史及藝術 |
| `introEnUs` | 簡介-英文 | string | 1000 |  | The Formosensis combines Alishan's rich railway history and art. |
| `price` | 價格區間敘述 | string | 1000 | [必填] | TWD 19,500 起 |
| `priceEnUs` | 價格區間敘述-英文 | string | 1000 |  | From TWD 19,500 |
| `minPrice` | 最低價格 | number | 5 | 包含車票的價格，要大於等於 322 元 (臺鐵假期最低票價為 321 元)<br>[必填] | 19500 |
| `addonPrice` | 附加商品總價 | number | 5 | 不含車票的價格，不依人數變更 (例如租車、飯店、桌菜)<br>[必填] | 500 |
| `ticketUrl` | 購票連結 | string | 1000 | [上架入口網時必填] | https://travel.ooo.com/detail?grpID=13153695-d48b-4306-a037-0eea41e1964c&lang=ZhTw |
| `ticketUrlEnUs` | 購票連結-英文 | string | 1000 |  | https://travel.ooo.com/detail?grpID=13153695-d48b-4306-a037-0eea41e1964c&lang=EnUs |
| `inst` | 旅遊產品行程注意事項 | string | 2000 | [上架入口網時必填] | 使用效期：須以指定日期方案使用<br>【購買限制】<br>* 單、兩人報名時，如兩人座位已滿則可能安排四人座位，並需與陌生人併桌，如造成不便敬請見諒。 |
| `instEnUs` | 旅遊產品行程注意事項-英文 | string | 2000 |  | Validity period: Must be used on the specified date<br>【Purchase restrictions】<br>* When registering individually or with each other, if both parties are already seated, a four-person table can be arranged, but you will need to share a table with strangers. We apologize for any inconvenience this may cause. |
| `descList` | 產品說明清單 | Object Array |  | 參考 descList 欄位說明<br>[至少一項] |  |

### descList 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `title` | 產品說明-標題 | string | 200 | [必填] | 產品介紹 |
| `titleEnUs` | 產品說明-標題-英文 | string | 200 |  | Product Introduction |
| `desc` | 產品說明-內文 | string | 2000 | [必填] | 阿里山森林鐵路歷經 15 年重建之路，於 2024 年 7 月迎來全線通車。<br>車廂以台灣特有種紅檜及扁柏木材打造天然低調窗框，並採用穹頂式設計，打造出開闊的空間與視覺感受。 |
| `descEnUs` | 產品說明-內文-英文 | string | 2000 |  | After 15 years of reconstruction, the Alishan Forest Railway was fully opened to traffic in July 2024.<br>The carriages feature natural, understated window frames made of Taiwan's endemic red cypress and Taiwan cypress wood, and adopt a dome-shaped design to create a spacious and visually appealing environment. |
| `pic` | 產品說明-圖片檔名 | string | 255 | 由 SFTP 上傳至 req 路徑下<br>限 JPG、PNG、GIF<br>寬度 1920 以上，2MB 以內 | Chiayi-Formosensis01.jpg |
| `videoUrl` | 產品說明-影音 URL | string | 2048 | 限 YouTube、Vimeo | https://www.youtube.com/watch?v=zIPbHTiZFCY |

### Response 欄位說明(Body)

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `holidayId` | 申請單號 | string | 14 |  | 20260428000001 |
| `errorMsg` | 錯誤訊息 | string | 100 |  |  |

### 其他說明

新增行程：
　1. 呼叫 TRH101 (不需傳入申請單號)
修改行程：
　1. 呼叫 TRH102 查詢申請單審核狀態，確認為 草稿/退回
　2. 呼叫 TRH101 並傳入申請單號
　　2-a. 傳入的行程資料將取代原申請行程


## TRH102 旅行社查詢行程審核結果

- 測試 URL：`https://210.242.36.163/tra-service-ext/trhagent/queryHoliday4Agency`


### Request 欄位說明(Body)

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `holidayId` | 申請單號 | string | 14 | 同 TRH101 response 申請單號 | 20260428000001 |

### Response 欄位說明(Body)

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `holidayScheduleDetail` | 臺鐵假期行程詳細資料 | Object |  | 參考 holidayScheduleDetail 欄位說明 |  |
| `errorMsg` | 錯誤訊息 | string | 100 |  |  |

### holidayScheduleDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `holidayId` | 申請單號 | string | 14 | 同 request 申請單號 | 20260428000001 |
| `holidayOrigId` | 旅行社產品編號 | string | 15 | 旅行社自行定義的產品編號 |  |
| `holidayType` | 旅遊類型 | string | 1 | 參考代碼定義#旅遊類型代碼表 | 3 |
| `holidayTheme` | 旅遊主題列表 | string Array | 2 | 參考代碼定義#旅遊主題代碼表 | "02","04" |
| `city` | 目的地 | string | 5 | 參考代碼定義#縣市代碼表 | 10010 |
| `theme` | 主題 | string | 300 |  | 嘉義-福森號觀光列車 \| 阿里山火車 |
| `themeEnUs` | 主題-英文 | string | 300 |  | Chiayi-Formosensis \| Alishan Forest Railway |
| `pics` | 主題圖片檔名清單 | string Array |  | 最多 5 張圖片檔名 |  |
| `departDateS` | 活動日期起 | string | 14 | yyyyMMddHHmmss | 20260104000000 |
| `departDateE` | 活動日期迄 | string | 14 | yyyyMMddHHmmss | 20260727235959 |
| `publishDateS` | 上架日期起 | string | 14 | yyyyMMddHHmmss | 20251204000000 |
| `publishDateE` | 上架日期迄 | string | 14 | yyyyMMddHHmmss | 20260727235959 |
| `isPublish` | 是否上架入口網 | boolean |  | true：上架　false：不上架 | true |
| `isFeatured` | 是否為精選行程 | boolean |  | true：是　false：否 | true |
| `intro` | 簡介 | string | 1000 |  | 福森號結合了阿里山豐富的鐵道歷史及藝術 |
| `introEnUs` | 簡介-英文 | string | 1000 |  | The Formosensis combines Alishan's rich railway history and art. |
| `price` | 價格區間敘述 | string | 1000 |  | TWD 19,500 起 |
| `priceEnUs` | 價格區間敘述-英文 | string | 1000 |  | From TWD 19,500 |
| `minPrice` | 最低價格 | number | 5 |  | 19500 |
| `addonPrice` | 附加商品總價 | number | 5 | 不含車票的價格，不依人數變更 (例如租車、飯店、桌菜) | 500 |
| `ticketUrl` | 購票連結 | string | 1000 |  | https://travel.ooo.com/detail?grpID=13153695-d48b-4306-a037-0eea41e1964c&lang=ZhTw |
| `ticketUrlEnUs` | 購票連結-英文 | string | 1000 |  | https://travel.ooo.com/detail?grpID=13153695-d48b-4306-a037-0eea41e1964c&lang=EnUs |
| `inst` | 旅遊產品行程注意事項 | string | 2000 |  | 使用效期：須以指定日期方案使用<br>【購買限制】<br>* 單、兩人報名時，如兩人座位已滿則可能安排四人座位，並需與陌生人併桌，如造成不便敬請見諒。 |
| `instEnUs` | 旅遊產品行程注意事項-英文 | string | 2000 |  | Validity period: Must be used on the specified date<br>【Purchase restrictions】<br>* When registering individually or with each other, if both parties are already seated, a four-person table can be arranged, but you will need to share a table with strangers. We apologize for any inconvenience this may cause. |
| `applyStatus` | 審核狀態 | number | 1 | 1：草稿　2：審核中　<br>3：退回　4：審核完成 | 1 |
| `rejectReason` | 退回原因 | string | 100 |  |  |
| `descList` | 產品說明清單 | Object Array |  | 參考 descList 欄位說明 |  |

### descList 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `title` | 產品說明-標題 | string | 200 |  | 產品介紹 |
| `titleEnUs` | 產品說明-標題-英文 | string | 200 |  | Product Introduction |
| `desc` | 產品說明-內文 | string | 2000 |  | 阿里山森林鐵路歷經 15 年重建之路，於 2024 年 7 月迎來全線通車。<br>車廂以台灣特有種紅檜及扁柏木材打造天然低調窗框，並採用穹頂式設計，打造出開闊的空間與視覺感受。 |
| `descEnUs` | 產品說明-內文-英文 | string | 2000 |  | After 15 years of reconstruction, the Alishan Forest Railway was fully opened to traffic in July 2024.<br>The carriages feature natural, understated window frames made of Taiwan's endemic red cypress and Taiwan cypress wood, and adopt a dome-shaped design to create a spacious and visually appealing environment. |
| `pic` | 產品說明-圖片檔名 | string | 255 |  | Chiayi-Formosensis01.jpg |
| `videoUrl` | 產品說明-影音 URL | string | 2048 |  | https://www.youtube.com/watch?v=zIPbHTiZFCY |

### 其他說明

欲使用 TRH101 更新申請單前，需先執行 TRH102 確認 審核狀態=草稿/退回，並取得 申請單號


## TRH103 旅行社傳入影音資料

- 測試 URL：`https://210.242.36.163/tra-service-ext/trhagent/createVideo4Agency`


### Request 欄位說明(Body)

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `holidayVideoDetail` | 臺鐵假期影音詳細資料 | Object |  | 參考 holidayVideoDetail 欄位說明<br>所有 "EnUs 英文" 欄位若未填寫完整，則不會於英文版網站上架 |  |

### holidayVideoDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `videoId` | 申請單號 | string | 14 | 若傳入既有申請單號，用於修改原申請單所有內容 (僅能修改 "草稿/退回" 狀態申請單) | 20260428000001 |
| `theme` | 主題 | string | 300 | [必填] | 澎湖福朋喜來登酒店：港景樂活 |
| `themeEnUs` | 主題-英文 | string | 300 |  | Four Points by Sheraton Penghu: Harbour View and Leisure |
| `pic` | 影音圖片檔名 | string |  | 由 SFTP 上傳至 req 路徑下<br>限 JPG、PNG、GIF<br>解析度 1138*640 (16:9) 以上，1MB 以內<br>[必填] |  |
| `videoUrl` | 影音 URL | string | 2048 | 限 YouTube、Vimeo<br>[必填] | https://www.youtube.com/watch?v=fUPytDW-7js |
| `publishDateS` | 上架日期起 | string | 14 | yyyyMMddHHmmss<br>[必填] | 20260101000000 |
| `publishDateE` | 上架日期迄 | string | 14 | yyyyMMddHHmmss<br>[必填] | 20991231235959 |
| `intro` | 簡介 | string | 1000 | [必填] | 離島首間五星飯店，俯瞰馬公港 |
| `introEnUs` | 簡介-英文 | string | 1000 |  | The first five-star hotel on the outlying island, overlooking Magong Port |

### Response 欄位說明(Body)

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `videoId` | 申請單號 | string | 14 |  | 20260428000001 |
| `errorMsg` | 錯誤訊息 | string | 100 |  |  |

### 其他說明

新增影音：
　1. 呼叫 TRH103 (不需傳入申請單號)
修改影音：
　1. 呼叫 TRH104 查詢申請單審核狀態，確認為 草稿/退回
　2. 呼叫 TRH103 並傳入申請單號
　　2-a. 傳入的影音資料將取代原申請資料


## TRH104 旅行社查詢影音審核結果

- 測試 URL：`https://210.242.36.163/tra-service-ext/trhagent/queryVideo4Agency`


### Request 欄位說明(Body)

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `videoId` | 申請單號 | string | 14 | 同 TRH103 response 申請單號 | 20260428000001 |

### Response 欄位說明(Body)

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `holidayVideoDetail` | 臺鐵假期影音詳細資料 | Object |  | 參考 holidayVideoDetail 欄位說明 |  |
| `errorMsg` | 錯誤訊息 | string | 100 |  |  |

### holidayVideoDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `videoId` | 申請單號 | string | 14 | 同 request 申請單號 | 20260428000001 |
| `theme` | 主題 | string | 300 |  | 澎湖福朋喜來登酒店：港景樂活 |
| `themeEnUs` | 主題-英文 | string | 300 |  | Four Points by Sheraton Penghu: Harbour View and Leisure |
| `pic` | 影音圖片檔名 | string |  |  |  |
| `videoUrl` | 影音 URL | string | 2048 | 限 YouTube、Vimeo | https://www.youtube.com/watch?v=fUPytDW-7js |
| `publishDateS` | 上架日期起 | string | 14 | yyyyMMddHHmmss | 20260101000000 |
| `publishDateE` | 上架日期迄 | string | 14 | yyyyMMddHHmmss | 20991231235959 |
| `intro` | 簡介 | string | 1000 |  | 離島首間五星飯店，俯瞰馬公港 |
| `introEnUs` | 簡介-英文 | string | 1000 |  | The first five-star hotel on the outlying island, overlooking Magong Port |
| `applyStatus` | 審核狀態 | number | 1 | 1：草稿　2：審核中　<br>3：退回　4：審核完成 | 1 |
| `rejectReason` | 退回原因 | string | 100 |  |  |

### 其他說明

欲使用 TRH103 更新申請單前，需先執行 TRH104 確認 審核狀態=草稿/退回，並取得 申請單號


## TRH105 旅行社查詢可販售車站

- 測試 URL：`https://210.242.36.163/tra-service-ext/trhagent/querySellingSta`


### Request 欄位說明(Body)

（無）

### Response 欄位說明(Body)

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `sellingStaDetail` | 可販售車站詳細資料 | Object Array |  | 參考 sellingStaDetail 欄位說明 |  |
| `errorMsg` | 錯誤訊息 | string | 100 |  |  |

### sellingStaDetail 欄位說明

| 欄位 | 名稱 | 型別 | 長度 | 說明 | 範例 |
|---|---|---|---|---|---|
| `staCode` | 車站代碼 | string | 4 |  | 1001 |
| `staName` | 車站中文名稱 | string | 5 |  | 臺北-環島 |
| `staZhtwTkt` | 車站中文票面名稱 | string | 4 | 因應票面大小限制，提供較短之名稱 | 臺北 |
| `staEngName` | 車站英文名稱 | string | 22 |  | Taipei Surround Island |
| `staEngTkt` | 車站英文票面名稱 | string | 10 | 因應票面大小限制，提供較短之名稱 | Taipei |
| `cityCode` | 車站所在縣市代碼 | string | 5 | 參考代碼定義#縣市代碼表 | 63000 |
| `isCommonSta` | 是否為常用車站 | boolean |  | true：是　false：否 | FALSE |

### 其他說明


## 代碼定義

### 訂單狀態代碼表

| 代碼 | 說明 |
|---|---|
| 2 | 已付款未取票 |
| 5 | 已取票 |
| 6 | APP多人分票 |
| 7 | 已取消 |
| 8 | 已退換票 |
| 10 | 逾期未付款 |
| 25 | 代售業者購票處理中 |
| 26 | 代售業者購票取消 |

### 座位狀態代碼表

| 代碼 | 說明 |
|---|---|
| 2 | 已付款未取票 |
| 4 | APP已分票待取票 |
| 5 | 已取票 |
| 6 | 已換票 |
| 7 | 已取消 |
| 8 | 已退票 |
| 9 | 已註銷 |
| 10 | 逾期未付款 |
| 23 | 代售業者購票處理中 |
| 24 | 代售業者購票取消 |

### 合作業者ID代碼表

| 代碼 | 說明 | 虛擬站代碼 | 序號 |
|---|---|---|---|
| ezTravel | 易遊網 | 8600 | 0000000001 |
| lionTravel | 雄獅旅行社 | 8601 | 0000000002 |
| kkday | 酷遊天國際旅行社 | 8602 | 0000000003 |
| klook | 客路 | 8603 | 0000000004 |

### 錯誤代碼表

| 代碼 | 說明 | 對應的API編號 |
|---|---|---|
| S00010 | 客戶證號格式不符 | TRH001 |
| S00011 | 超過每人乘車日允許訂票張數 | TRH001 |
| S00018 | 車站代碼錯誤 | TRH001, TRH009 |
| S00035 | 特殊票種須輸入憑證代碼 | TRH001 |
| S00084 | 訂票車種非對號列車 | TRH001 |
| S00089 | 該區間剩餘座位不足 | TRH001 |
| S00090 | 無符合查詢條件資料 | TRH008, TRH009 |
| S00097 | 該車次可訂票時間(含當日訂票)已過 | TRH001 |
| S00101 | 乘車日期尚未開放訂票 | TRH001, TRH009 |
| S00104 | 無此座位資料 | TRH002 |
| S00105 | 無訂單資料 | TRH002, TRH003 |
| S00106 | 座位紀錄鍵值未輸入 | TRH002 |
| S00107 | 身分票種未輸入 | TRH002 |
| S00110 | 訂單狀態不允許更新 | TRH002 |
| S00119 | 無此列車資訊 | TRH001 |
| S00137 | 參數未輸入 | TRH001, TRH002, TRH003, TRH004, TRH005, TRH006, TRH007, TRH008, TRH009 |
| S00147 | 此來源代碼不允許使用此功能 | TRH001, TRH002, TRH003, TRH004, TRH005, TRH006, TRH007, TRH008, TRH009 |
| S00174 | 不允許更新票券劃座與異級票 | TRH006, TRH007 |
| S00181 | 交易代碼、交易序號資料異常 | TRH005, TRH007 |
| S00230 | 繳納金額不符合規定金額 | TRH007 |
| S00401 | 已超過可退票時間 | TRH004, TRH005 |
| S00405 | 車票狀態不允許退票 | TRH004, TRH005 |
| S10033 | 車票狀態不允許更新票種 | TRH002 |
| S10034 | 愛陪票種數量不應大於愛心加愛孩票種數量 | TRH002, TRH004, TRH005, TRH006, TRH007 |
| S10042 | 起站代碼輸入錯誤 | TRH001 |
| S10043 | 到站代碼輸入錯誤 | TRH001 |
| S10097 | 此證號已被停權 | TRH001 |
| S10098 | 查無此列車資訊或起訖站非停靠站 | TRH001 |
| S10118 | 外部系統訂單編號與票務系統車票訂單號碼無法對應 | TRH008 |
| S10119 | 外部系統訂單編號重複 | TRH001 |
| S10120 | 外部系統交易序號重複 | TRH001, TRH002, TRH005, TRH007 |
| S10121 | 外部系統ID或外部系統訂單編號為空值 | TRH001, TRH002, TRH003, TRH004, TRH005, TRH006, TRH007, TRH008, TRH009 |
| S11105 | 此座位態樣不能在此管道訂票或購票 | TRH001 |
| S11106 | 此身分票種不能在此管道訂票或購票 | TRH001 |
| S11107 | 此座位種類不能在此管道訂票或購票 | TRH001 |
| S11108 | 此票券種類不能在此管道訂票或購票 | TRH001 |
| S11138 | 台鐵假期不允許訂購加班實名制車次 | TRH001 |
| S30019 | 查無座位檔資料 | TRH002 |
| S30022 | 訂單狀態不允許操作此功能 | TRH002, TRH003 |
| S30023 | 座位檔狀態不允許操作此功能 | TRH002 |
| S30034 | 欲取票車票內有座位種類不允許該來源取票 | TRH002 |
| S31001 | 車票狀態錯誤，無法更新車票 | TRH002 |
| S31006 | 查無車票資料 | TRH002, TRH004, TRH005 |
| S31007 | 訂單狀態錯誤，無法更新車票 | TRH002 |
| S53101 | 查無車票訂單紀錄 | TRH002, TRH003, TRH004, TRH005, TRH006, TRH007, TRH008 |
| S53201 | 查無車票 | TRH002, TRH004, TRH005, TRH006, TRH007 |
| S60001 | 已超過可換票時間 | TRH006, TRH007 |
| S60002 | 車票狀態不允許換票 | TRH006, TRH007 |
| S60006 | 執行退換便當作業失敗 | TRH006, TRH007 |
| S60008 | 舊票訂單號碼與傳入參數不同 | TRH006, TRH007 |
| S60010 | 換票新車票座位鍵值未傳入 | TRH006, TRH007 |
| S60011 | 換票舊車票座位鍵值重複 | TRH006, TRH007 |
| S60012 | 查無原車票資料 | TRH006, TRH007 |
| S60013 | 查無新車票資料 | TRH006, TRH007 |
| S60014 | 新車票狀態不允許換票 | TRH006, TRH007 |
| S60015 | 換票新車票座位鍵值重複 | TRH006, TRH007 |
| S60016 | 換票新車票座位鍵值重複 | TRH006, TRH007 |
| S60018 | 換票退補金額不正確 | TRH006, TRH007 |
| S60105 | 非新訂單不允許換票 | TRH006, TRH007 |
| S60112 | 郵輪接駁車票及郵輪車票只允許換票種 | TRH006, TRH007 |
| S60118 | 原票不可為新票的加價票 | TRH006, TRH007 |
| S60124 | 代售車票只能換相同種類的代售車票 | TRH006, TRH007 |
| S60601 | 一般票不可更換起訖站 | TRH006, TRH007 |
| S60603 | 該座位種類不可晚點兌換成騰雲座艙 | TRH006, TRH007 |
| S60808 | 超過可換票次數 | TRH006, TRH007 |
| S67004 | 傳入的票種相同 | TRH006, TRH007 |
| S67006 | 超過可換票時間 | TRH006, TRH007 |
| S70005 | 該訂單車票不可使用此退票原因退票 | TRH004, TRH005 |
| S70200 | 車票狀態不允許取消 | TRH003 |
| S70201 | 有接駁車車票須先取消或退接駁車車票 | TRH004, TRH005 |
| S70202 | 非有效退換票日期 | TRH004, TRH005, TRH006, TRH007 |
| S70203 | 不允許自訂退票起訖區間 | TRH004, TRH005 |
| S70204 | 自訂手續費大於應退款金額 | TRH004, TRH005 |
| S70205 | 已有退票紀錄，不允許重複退票 | TRH004, TRH005 |
| S70208 | 查無退票待處理紀錄 | TRH004, TRH005 |
| S70209 | 退票退款失敗 | TRH005 |
| S70213 | 不是在代售業者端付款，不允許在代售業者端退票 | TRH004, TRH005 |
| S70247 | 已過取票或付款期限，不能取消訂單 | TRH003 |
| S70249 | 該退票原因於乘車日之後才可退票 | TRH004, TRH005 |
| S70255 | 退費區間不連續，無法計算退費金額 | TRH004, TRH005 |
| S70256 | 退費方式與付款方式不同，不允許在代售業者端退票 | TRH004, TRH005 |
| S72011 | 傳入的參數有誤或空值 | TRH001, TRH002, TRH003, TRH004, TRH005, TRH006, TRH007, TRH008, TRH009 |
| S99221 | 欲取票車票內有票券種類不允許該來源取票 | TRH002 |
| S99226 | 欲取票車票內有身分票種不允許該來源取票 | TRH002 |
| S99230 | 已逾車票可取票時間 | TRH002 |
| S99300 | 查無交易歷程主檔 | TRH005, TRH007 |
| S99302 | 該交易已結束，且傳入交易時間與前次交易時間不符 | TRH005, TRH007 |
| S99307 | 車票座位紀錄已付款 | TRH005, TRH007 |
| S99309 | 收款紀錄新增失敗 | TRH005, TRH007 |
| S99310 | 該交易已結束，且傳入模組代碼與前次不符 | TRH005, TRH007 |
| S99312 | 交易結束時間不應早於交易開始時間 | TRH005, TRH007 |
| S99999 | 非預期性錯誤 | TRH001, TRH002, TRH003, TRH004, TRH005, TRH006, TRH007, TRH008, TRH009 |
| S11137 | 套票價格不符合銷售規則 | TRH002, TRH004, TRH005, TRH006, TRH007 |
| O00004 | 服務回應錯誤，請洽相關系統。 | TRH101, TRH102, TRH103, TRH104, TRH105 |
| O00005 | 服務傳入參數錯誤，請洽相關系統。 | TRH101, TRH102, TRH103, TRH104 |
| O00024 | 臺鐵假期行程申請單號不存在。 | TRH101, TRH102 |
| O00025 | 臺鐵假期行程狀態非草稿或駁回，無法修改。 | TRH101 |
| O00026 | 臺鐵假期影音申請單號不存在。 | TRH103, TRH104 |
| O00027 | 臺鐵假期影音狀態非草稿或駁回，無法修改。 | TRH103 |
| O99999 | 系統非預期性錯誤，請洽相關系統。 | TRH101, TRH102, TRH103, TRH104, TRH105 |
| SY0001 | 建立訂單成功 | TRH001 |
| SY0002 | 建立訂單失敗 | TRH001 |
| SY0006 | 建立訂單傳入參數未輸入 | TRH001 |
| SY0011 | 客戶證號未輸入 | TRH001 |
| SY0012 | 客戶證號不正確 | TRH001 |
| SY0016 | 客戶證號類型未輸入 | TRH001 |
| SY0017 | 客戶證號類型不正確 | TRH001 |
| SY0021 | 一般座張數未輸入 | TRH001 |
| SY0022 | 一般座張數不正確 | TRH001 |
| SY0026 | 行程細節清單未輸入 | TRH001 |
| SY0027 | 行程細節清單不正確 | TRH001 |
| SY0031 | 起站代碼未輸入 | TRH001 |
| SY0032 | 起站代碼不正確 | TRH001 |
| SY0036 | 到站代碼未輸入 | TRH001 |
| SY0037 | 到站代碼不正確 | TRH001 |
| SY0041 | 乘車日期未輸入 | TRH001 |
| SY0042 | 乘車日期不正確 | TRH001 |
| SY0046 | 車次清單未輸入 | TRH001 |
| SY0047 | 車次清單不正確 | TRH001 |
| SY0201 | 確認訂單成功 | TRH002 |
| SY0202 | 確認訂單失敗 | TRH002 |
| SY0206 | 確認訂單傳入參數未輸入 | TRH002 |
| SY0211 | 確認訂單明細清單未輸入 | TRH002 |
| SY0212 | 確認訂單明細清單不正確 | TRH002 |
| SY0216 | 車票訂單號碼未輸入 | TRH002 |
| SY0217 | 車票訂單號碼不正確 | TRH002 |
| SY0221 | 確認訂單車票座位清單未輸入 | TRH002 |
| SY0222 | 確認訂單車票座位清單不正確 | TRH002 |
| SY0226 | 座位檔唯一值未輸入 | TRH002 |
| SY0227 | 座位檔唯一值不正確 | TRH002 |
| SY0231 | 身分票種未輸入 | TRH002 |
| SY0232 | 身分票種不正確 | TRH002 |
| SY0236 | 身分憑證號碼未輸入 | TRH002 |
| SY0237 | 身分憑證號碼不正確 | TRH002 |
| SY1401 | 取消訂單成功 | TRH003 |
| SY1402 | 取消訂單失敗 | TRH003 |
| SY1406 | 取消訂單傳入參數未輸入 | TRH003 |
| SY1411 | 取消訂單明細清單未輸入 | TRH003 |
| SY1412 | 取消訂單明細清單不正確 | TRH003 |
| SY1416 | 車票訂單號碼未輸入 | TRH003 |
| SY1417 | 車票訂單號碼不正確 | TRH003 |
| SY1601 | 退票試算成功 | TRH004 |
| SY1602 | 退票試算失敗 | TRH004, TRH005 |
| SY1606 | 退票試算傳入參數未輸入 | TRH004 |
| SY1611 | 退票試算明細清單未輸入 | TRH004 |
| SY1612 | 退票試算明細清單不正確 | TRH004, TRH005 |
| SY1616 | 車票訂單號碼未輸入 | TRH004, TRH005 |
| SY1617 | 車票訂單號碼不正確 | TRH004, TRH005 |
| SY1621 | 退票車票座位清單未輸入 | TRH004, TRH005 |
| SY1622 | 退票車票座位清單不正確 | TRH004, TRH005 |
| SY1626 | 座位檔唯一值未輸入 | TRH004, TRH005 |
| SY1627 | 座位檔唯一值不正確 | TRH004, TRH005 |
| SY1631 | 票號未輸入 | TRH004, TRH005 |
| SY1632 | 票號不正確 | TRH004, TRH005 |
| SY1636 | 退票原因未輸入 | TRH004, TRH005 |
| SY1637 | 退票原因不正確 | TRH004, TRH005 |
| SY1641 | 退費起站代碼未輸入 | TRH004, TRH005 |
| SY1642 | 退費起站代碼不正確 | TRH004, TRH005 |
| SY1646 | 退費到站代碼未輸入 | TRH004, TRH005 |
| SY1647 | 退費到站代碼不正確 | TRH004, TRH005 |
| SY1651 | 自訂退費金額未輸入 | TRH004, TRH005 |
| SY1652 | 自訂退費金額不正確 | TRH004, TRH005 |
| SY1656 | 自訂手續費未輸入 | TRH004, TRH005 |
| SY1657 | 自訂手續費不正確 | TRH004, TRH005 |
| SY1661 | 自訂退票備註未輸入 | TRH004, TRH005 |
| SY1662 | 自訂退票備註不正確 | TRH004, TRH005 |
| SY1666 | 實退金額未輸入 | TRH004, TRH005 |
| SY1667 | 實退金額不正確 | TRH004, TRH005 |
| SY1671 | 自訂退費票種未輸入 | TRH004, TRH005 |
| SY1672 | 自訂退費票種不正確 | TRH004, TRH005 |
| SY1676 | 自訂退費車種未輸入 | TRH004, TRH005 |
| SY1677 | 自訂退費車種不正確 | TRH004, TRH005 |
| SY1801 | 退票成功 | TRH005 |
| SY1802 | 退票失敗 | TRH005 |
| SY1806 | 退票傳入參數未輸入 | TRH005 |
| SY1811 | 退票明細清單未輸入 | TRH005 |
| SY1812 | 退票明細清單不正確 | TRH005 |
| SY2001 | 換票試算成功 | TRH006 |
| SY2002 | 換票試算失敗 | TRH006, TRH007 |
| SY2006 | 換票試算傳入參數未輸入 | TRH006 |
| SY2011 | 換票試算明細清單未輸入 | TRH006 |
| SY2012 | 換票試算明細清單不正確 | TRH006, TRH007 |
| SY2016 | 車票訂單號碼未輸入 | TRH006, TRH007 |
| SY2017 | 車票訂單號碼不正確 | TRH006, TRH007 |
| SY2021 | 換票車票座位清單未輸入 | TRH006, TRH007 |
| SY2022 | 換票車票座位清單不正確 | TRH006, TRH007 |
| SY2026 | 座位檔唯一值未輸入 | TRH006, TRH007 |
| SY2027 | 座位檔唯一值不正確 | TRH006, TRH007 |
| SY2031 | 票號未輸入 | TRH006, TRH007 |
| SY2032 | 票號不正確 | TRH006, TRH007 |
| SY2036 | 身分票種未輸入 | TRH006, TRH007 |
| SY2037 | 身分票種不正確 | TRH006, TRH007 |
| SY2041 | 身分憑證號碼未輸入 | TRH006, TRH007 |
| SY2042 | 身分憑證號碼不正確 | TRH006, TRH007 |
| SY2046 | 退補金額未輸入 | TRH006, TRH007 |
| SY2047 | 退補金額不正確 | TRH006, TRH007 |
| SY2201 | 換票成功 | TRH007 |
| SY2202 | 換票失敗 | TRH007 |
| SY2206 | 換票傳入參數未輸入 | TRH007 |
| SY2211 | 換票明細清單未輸入 | TRH007 |
| SY2212 | 換票明細清單不正確 | TRH007 |
| SY2401 | 查詢訂單成功 | TRH008 |
| SY2402 | 查詢訂單失敗 | TRH008 |
| SY2403 | 查詢交易紀錄失敗 | TRH008 |
| SY2406 | 查詢訂單傳入參數未輸入 | TRH008 |
| SY2411 | 車票訂單號碼未輸入 | TRH008 |
| SY2412 | 車票訂單號碼不正確 | TRH008 |
| SY2601 | 查詢餘座成功 | TRH009 |
| SY2602 | 查詢餘座失敗 | TRH009 |
| SY2603 | 查詢列車時刻失敗 | TRH009 |
| SY2606 | 查詢餘座傳入參數未輸入 | TRH009 |
| SY2607 | 查詢列車時刻傳入參數未輸入 | TRH009 |
| SY2611 | 乘車日期未輸入 | TRH009 |
| SY2612 | 乘車日期不正確 | TRH009 |
| SY2616 | 起站代碼未輸入 | TRH009 |
| SY2617 | 起站代碼不正確 | TRH009 |
| SY2621 | 到站代碼未輸入 | TRH009 |
| SY2622 | 到站代碼不正確 | TRH009 |
| SY2626 | 一般座張數未輸入 | TRH009 |
| SY2627 | 一般座張數不正確 | TRH009 |
| SY2631 | 查詢時段方式未輸入 | TRH009 |
| SY2632 | 查詢時段方式不正確 | TRH009 |
| SY2636 | 查詢開始時間未輸入 | TRH009 |
| SY2637 | 查詢開始時間不正確 | TRH009 |
| SY2638 | 查詢開始時間未小於結束時間 | TRH009 |
| SY2641 | 查詢結束時間未輸入 | TRH009 |
| SY2642 | 查詢結束時間不正確 | TRH009 |
| SY9001 | 外部系統交易序號未輸入 | TRH001, TRH002, TRH003, TRH005, TRH007 |
| SY9002 | 外部系統交易序號不正確 | TRH001, TRH002, TRH003, TRH005, TRH007 |
| SY9006 | 外部系統交易時間未輸入 | TRH001, TRH002, TRH003, TRH005, TRH007 |
| SY9007 | 外部系統交易時間不正確 | TRH001, TRH002, TRH003, TRH005, TRH007 |
| SY9011 | 訂單明細清單未輸入 | TRH003, TRH004, TRH005, TRH006, TRH007, TRH008 |
| SY9012 | 訂單明細清單不正確 | TRH003, TRH004, TRH005, TRH006, TRH007, TRH008 |
| SY9016 | 車票訂單號碼未輸入 | TRH003, TRH004, TRH005, TRH006, TRH007, TRH008 |
| SY9017 | 車票訂單號碼不正確 | TRH003, TRH004, TRH005, TRH006, TRH007, TRH008 |
| SY9021 | 車票座位清單未輸入 | TRH003, TRH004, TRH005, TRH006, TRH007 |
| SY9022 | 車票座位清單不正確 | TRH003, TRH004, TRH005, TRH006, TRH007 |
| SY9026 | 訂單狀態清單未輸入 | TRH003, TRH004, TRH005, TRH006, TRH007, TRH008 |
| SY9027 | 訂單狀態清單不正確 | TRH003, TRH004, TRH005, TRH006, TRH007, TRH008 |
| SY9031 | 車票狀態清單未輸入 | TRH003, TRH004, TRH005, TRH006, TRH007 |
| SY9032 | 車票狀態清單不正確 | TRH003, TRH004, TRH005, TRH006, TRH007 |
| SZ0001 | 外部系統ID未輸入 | TRH001, TRH002, TRH003, TRH004, TRH005, TRH006, TRH007, TRH008, TRH009 |
| SZ0002 | 外部系統ID不正確 | TRH001, TRH002, TRH003, TRH004, TRH005, TRH006, TRH007, TRH008, TRH009 |
| SZ0006 | 外部系統訂單編號未輸入 | TRH001, TRH002, TRH003, TRH004, TRH005, TRH006, TRH007, TRH008, TRH009 |
| SZ0007 | 外部系統訂單編號不正確 | TRH001, TRH002, TRH003, TRH004, TRH005, TRH006, TRH007, TRH008, TRH009 |
| SZ0011 | 臺鐵假期行程申請單號未輸入 | TRH001, TRH002, TRH003, TRH004, TRH005, TRH006, TRH007, TRH008, TRH009 |
| SZ0012 | 臺鐵假期行程申請單號不正確 | TRH001, TRH002, TRH003, TRH004, TRH005, TRH006, TRH007, TRH008, TRH009 |
| SZ9001 | 建立者未輸入 | TRH001, TRH002, TRH003, TRH004, TRH005, TRH006, TRH007, TRH008, TRH009 |
| SZ9002 | 建立者不正確 | TRH001, TRH002, TRH003, TRH004, TRH005, TRH006, TRH007, TRH008, TRH009 |
| SZ9006 | 建立者IP未輸入 | TRH001, TRH002, TRH003, TRH004, TRH005, TRH006, TRH007, TRH008, TRH009 |
| SZ9007 | 建立者IP不正確 | TRH001, TRH002, TRH003, TRH004, TRH005, TRH006, TRH007, TRH008, TRH009 |
| SZ9011 | 來源代碼未輸入 | TRH001, TRH002, TRH003, TRH004, TRH005, TRH006, TRH007, TRH008, TRH009 |
| SZ9012 | 來源代碼不正確 | TRH001, TRH002, TRH003, TRH004, TRH005, TRH006, TRH007, TRH008, TRH009 |
| SZ9016 | 站代碼未輸入 | TRH001, TRH002, TRH003, TRH004, TRH005, TRH006, TRH007, TRH008, TRH009 |
| SZ9017 | 站代碼不正確 | TRH001, TRH002, TRH003, TRH004, TRH005, TRH006, TRH007, TRH008, TRH009 |
| SZ9021 | 商店代碼未輸入 | TRH001, TRH002, TRH003, TRH004, TRH005, TRH006, TRH007, TRH008, TRH009 |
| SZ9022 | 商店代碼不正確 | TRH001, TRH002, TRH003, TRH004, TRH005, TRH006, TRH007, TRH008, TRH009 |
| SZ9026 | 售票窗口或機器代碼未輸入 | TRH001, TRH002, TRH003, TRH004, TRH005, TRH006, TRH007, TRH008, TRH009 |
| SZ9027 | 售票窗口或機器代碼不正確 | TRH001, TRH002, TRH003, TRH004, TRH005, TRH006, TRH007, TRH008, TRH009 |
| SZ9999 | 執行時期例外錯誤 | TRH001, TRH002, TRH003, TRH004, TRH005, TRH006, TRH007, TRH008, TRH009 |

### 身分票種代碼表

| 代碼 | 說明 |
|---|---|
| 0 | 未知 (訂票時未選擇票種) |
| 1 | 全票 |
| 2 | 孩童 |
| 3 | 敬老 |
| 4 | 愛心 |
| 5 | 愛陪 |

### 縣市代碼表

| 代碼 | 說明 |
|---|---|
| 63000 | 臺北 |
| 65000 | 新北 |
| 68000 | 桃園 |
| 10004 | 新竹 |
| 10005 | 苗栗 |
| 66000 | 臺中 |
| 10007 | 彰化 |
| 10008 | 南投 |
| 10009 | 雲林 |
| 10010 | 嘉義 |
| 67000 | 臺南 |
| 64000 | 高雄 |
| 10013 | 屏東 |
| 10014 | 臺東 |
| 10015 | 花蓮 |
| 10002 | 宜蘭 |
| 10017 | 基隆 |
| 99999 | 離島/其它 |

### 車種代碼表

| 代碼 | 說明 |
|---|---|
| 1 | 太魯閣 |
| 2 | 普悠瑪 |
| 3 | 自強 |
| 4 | 莒光 |
| 5 | 復興 |
| 6 | 區間 |
| 7 | 普快 |
| 8 | 阿里山(森鐵) |
| 9 | 中興(森鐵) |
| 10 | 區間快 |
| 11 | 自強(3000) |

### 旅遊類型代碼表

| 代碼 | 說明 |
|---|---|
| 1 | 臺鐵＋飯店 |
| 2 | 臺鐵＋行程 |
| 3 | 臺鐵＋票券 |
| 4 | 臺鐵＋租車 |

### 退票原因代碼表

| 代碼 | 說明 |
|---|---|
| 100 | 一般退費 |
| 300 | 晚點賠償退費 |
| 402 | 健康因素/車禍全程無法乘車不及退票 |
| 403 | 健康因素中途下車 |
| 600 | 事故(未搭乘) |
| 601 | 事故(已搭乘) |
| 603 | 事故(車種高改低) |
| 701 | 空調故障 |
| 702 | 座椅故障 |
| 703 | 重號退費 |
| 900 | 颱風海警期間車票 |
| 901 | 前後相關聯車票 |
| 1102 | 遺失或遺忘攜帶(收手續費) |
| 1103 | 遺失或遺忘攜帶(不收手續費) |
| 1401 | 航班/船班停駛或道路臨時性中斷不及退票 |
| 1404 | 解除契約(不可歸責於旅客) |

### 旅遊主題代碼表

| 代碼 | 說明 |
|---|---|
| 01 | 親子旅行 |
| 02 | 鐵道特色 |
| 03 | 環島首選 |
| 04 | 登山步道 |
| 05 | 看海假期 |
| 06 | 復古之旅 |
| 07 | 觀光列車 |
| 08 | 頂級鳴日號 |
| 09 | 阿里山日出 |
| 10 | 九族櫻花 |
| 11 | 必去秘境 |
| 12 | 澎湖花火節 |
| 13 | 賞花趣 |
| 14 | 東海岸解憂 |
| 15 | 避暑早鳥多玩法 |
| 16 | 賞櫻桐花趣 |
| 17 | 綠色隧道騎透透 |
| 18 | 太魯閣星光派對 |
| 19 | 五星級海風號 |
| 20 | 茶境匠心 |
| 99 | 其他 (入口網不顯示) |

### 人工退票處理狀態代碼表

| 代碼 | 說明 |
|---|---|
| 1 | 核准 |
| 2 | 駁回 |
| 3 | 補件審查中 |

### 退還手續費方式代碼表

| 代碼 | 說明 |
|---|---|
| 1 | 現金 |
| 6 | 代售業者作業金 |
