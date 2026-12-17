# 台鐵 TRH 介接規格

| 檔案 | 說明 |
|------|------|
| `DD_CII_合作業者介接_台鐵假期_20261110.xlsx` | 台鐵官方規格原檔（版本 26.11.1，2026-11-10） |
| `TRH_API_MOCK_REF.md` | 撰寫 `trh_mock` 用的精簡版（自動產生，勿手改） |
| `extract_spec.py` | 產生上面 md 的腳本；規格更新時重跑 |

```bash
python3 docs/trh_spec/extract_spec.py "docs/trh_spec/DD_CII_合作業者介接_台鐵假期_20261110.xlsx" docs/trh_spec/TRH_API_MOCK_REF.md
```
（需要 `openpyxl`）

## 精簡版收錄範圍

- 收錄：共用電文格式、加解密規範、14 支即時 API（TRH001~009、TRH101~105）的路徑、Request／Response Body 欄位、其他說明，以及全部代碼表（含錯誤代碼）
- 不收：版本歷程、SFTP 帳密欄位、報表檔（TRH2xx／3xx，走 SFTP 不是 API）、共用 header 欄位表（已整理在 md 開頭）
- 規格裡的 Request／Response Sample **只有結構示意、沒有實際範例值**，mock 回應要依欄位表自己組

## 與程式碼的差異（2026-11-26 比對，欄位名稱層級）

| API | 差異 | 影響 |
|-----|------|------|
| TRH008 查詢訂單 | 規格的 Response 有 `refundAmount`、`refundFee`、`actualRefundAmount`、`refundTime`、`exchangeTime`、`originalPsgrType`，程式的 Output 沒有 | 程式讀不到退換票金額與時間；需確認是否刻意不用 |
| TRH009 查詢餘座 | 程式 Input 多送 `extOrderNo`，規格沒有 | 多送的欄位應會被忽略，無害 |
| TRH101／TRH102 行程 | 程式多了 `isAvail`、`addonPriceSingle`；規格分別在 26.6.11、26.7.7 版已移除 | 舊欄位殘留，無害但該清掉 |
| 其餘 9 支 | 欄位一致 | — |

## 與 repo 內 `docs/reference/TRH_TELEGRAM_SPEC.md` 的差異

- repo 版來源為 `台鐵電文SPEC_20260827.xlsx`，比本檔舊約 2.5 個月
- repo 版**沒有 TRH105**（查詢可販售車站），本檔有
- 報表編號已改：repo 版 TRH201~207 → 本檔 TRH201／211／221／231／241／251（台鐵給旅行社）、TRH301／311／321／331／341（旅行社給台鐵）
- 10 月後的檢核規則（TRH001 車次格式、乘車日期範圍、`extTransactionNo` 重複檢核 S10120 等）只在本檔
- 加解密：本檔註明雄獅用 MGF1-SHA256（kkday／klook 用 SHA1），與程式 `RSAEncryptionPadding.OaepSHA256` 一致
