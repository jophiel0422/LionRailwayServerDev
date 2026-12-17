# trh_mock — 台鐵 TRH API 假服務

本機連不到台鐵 SIT（疑似 IP 白名單），用這個服務取代。電文格式、加解密依台鐵規格 26.11.1
（`docs/trh_spec/TRH_API_MOCK_REF.md`），14 支 API 全部支援。

## 啟動

```bash
dotnet run trh_mock/app.cs
```

預設 `http://127.0.0.1:6706`（換位址設 `TRH_MOCK_URL`）。每筆請求會在終端機印出解密後的 Request 與 Response。

> 也可用 `/mock`（Claude Code 對話）或 `./tools/mock.sh [up|down|status|logs] [all|serp|trh]` 在背景開關，log 在 `_logs/`。

## CENTCTRLAPI 端設定（本機覆寫，不改 repo）

```
TRH:BaseUrl = http://127.0.0.1:6706/tra-service-ext/trhagent/
TRH:KeyName = <railway_server 絕對路徑>/trh_mock/keys/local_public.pem
```

`AesHelper` 用 `Path.Combine(..., "Keys", keyName)` 讀金鑰，`keyName` 為絕對路徑時會直接採用，所以金鑰不必放進 repo。

## 檔案

| 檔案 | 說明 |
|------|------|
| `app.cs` | 服務本體（.NET 10 單檔程式） |
| `scenarios.json` | 情境設定，每次請求重新讀取，改完存檔即生效 |
| `keys/local_public.pem` | 給主程式加密 AES 金鑰用 |
| `keys/local_private.pem` | mock 解密用（權限 600，勿外傳；與台鐵無關，外洩只影響本機） |
| `data/stations.json` | TRH105 回傳的 242 個車站，匯出自本機 DB `TraStaid` |
| `data/state.json` | 訂單、行程、影音、已用交易序號（自動產生；`POST /_mock/reset` 清空） |
| `test/flow.cs` | 端對端測試，20 項 |

## 行為

訂單有狀態，可以接著做完整流程：

| API | 行為 |
|-----|------|
| TRH001 訂票 | 建訂單（狀態 25 購票處理中、座位 23），付款期限 30 分鐘；檢查車站代碼、`extOrderNo` 重複（S10119） |
| TRH002 確認 | 依身分票種計價、產生 15 碼票號與 QR code，訂單／座位改為 2；交易序號重複回 S10120 |
| TRH003 取消 | 僅限狀態 25，改為 26／座位 24 |
| TRH004／005 退票 | 試算票價 − 手續費；確認後座位改 8，全退則訂單改 8；重複退回 S00405 |
| TRH006／007 換票種 | 計算差額；確認後換票號；同票種回 S67004 |
| TRH008 查訂單 | 依 `extOrderNo` 回所有車次；含規格的退換票欄位（主程式目前未讀）；查無回 S10118 |
| TRH009 查餘座 | 查詢區間內每 90 分鐘一班，車程 135 分鐘 |
| TRH101／103 傳入 | 新增給 14 碼申請單號；修改需為草稿／退回，否則 O00025 |
| TRH102／104 查審核 | 回存下的資料；審核狀態由 `scenarios.json` 的 `review` 決定（預設 4 審核完成） |
| TRH105 可販售車站 | 回 `data/stations.json` |

其他：
- 共用檢查：`transCode` 與路徑不符、解密失敗 → S72011；`extSrcId` 不是 `lionTravel` → S00147
- 價格與退票手續費在 `scenarios.json` 的 `pricing`（全票 583、優待 292、手續費 20）
- `boolAsString: true`：布林值以字串 `"true"`／`"false"` 回傳，比照實際台鐵行為（主程式有對應的 Replace 處理）
- 失敗時依規格只回 header、沒有 body

## 情境切換（scenarios.json）

在 `apis` 下改某支 API 的設定：

| 設定 | 效果 |
|------|------|
| `{ "mode": "success" }` | 正常處理（預設） |
| `{ "mode": "error", "msgCode": "S00089", "msgDesc": "該區間剩餘座位不足" }` | 回指定錯誤碼 |
| `{ "mode": "waf" }` | 回台鐵 WAF 拒絕頁（HTML，含 `Request Rejected`），觸發主程式重試 |
| `{ "mode": "http500" }` | HTTP 500 |
| `{ "mode": "timeout", "delaySeconds": 10 }` | 延遲回應（主程式單次逾時 5 秒） |
| 加上 `"times": 3` | 只套用前 3 次，之後恢復成功（測重試）；改檔後計數歸零 |

`latencyMs` 可為所有請求加固定延遲。

## 測試

```bash
dotnet run trh_mock/test/flow.cs
```

需先啟動 mock；會先清空 state。

## 與真實台鐵的已知差異

- 車次、時刻、座位、票號、QR code 都是假資料；不檢核可預售日期、每人張數等台鐵端規則
- 退票手續費固定值，非台鐵實際計算規則
- 只依規格與程式碼推測格式，尚未對照實際台鐵回應（若能取得測試站 `ApiCallLog` 的 `responseJson` 可再校正）
