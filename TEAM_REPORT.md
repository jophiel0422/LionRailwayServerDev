# 回報團隊清單

接手 CENTCTRLAPI 過程中發現、需要團隊確認或處理的事項。路徑皆相對於 repo 根目錄（`server_repo/`）。

狀態：`待回報` → `已回報` → `已處理`／`不處理`

---

## A. 安全性（建議優先）

| # | 項目 | 位置 | 說明 | 建議 | 狀態 |
|---|------|------|------|------|------|
| A1 | 設定檔含明碼密碼 | `LionTech.InAPI.CENTCTRLAPI/appsettings.json:80-83` | `TRHSftp` 測試區密碼為明碼；**註解中還寫了正式區的主機與密碼** | 移出設定檔（環境變數／機密管理），正式區密碼已曝光於 git 歷史 → 建議更換 | 待回報 |
| A2 | 未加密的 AES 金鑰印到 log | `LionTech.InAPI.CENTCTRLAPI/Infrastructure/HttpClients/Security/AesHelper.cs:94` | 每次呼叫台鐵都 `Console.WriteLine("UnDecryptedKey:" + ...)`，正式環境 log 可據此解開與台鐵的通訊內容 | 移除該行 | 待回報 |
| A3 | Teams webhook 完整 URL（含簽章）寫在設定檔 | `appsettings.json` 的 `TeamsWebhook`、`TeamsWebhookInternal`；`appsettings.Development.json` 的 `Logging:Teams:Webhook` | 任何拿到 repo 的人都能往該頻道發訊息 | 移出設定檔 | 待回報 |
| A4 | 連線字串加密金鑰在共用套件內 | `Infrastructure/Persistence/DbConnectionFactory.cs`（`LionTech.Utility.Security.Decrypt`） | 有套件即可解開，加密效果有限 | 知悉即可，或改用機密管理 | 待回報 |
| A5 | 套件有已知弱點 | `LionTech.InAPI.CENTCTRLAPI.csproj` | `dotnet restore` 警告：`AutoMapper` 16.2.0（高，GHSA-6vhm-j9h7-f9gh、GHSA-gpwp-5797-mjff）、`System.IO.Packaging` 8.0.0（高，GHSA-f32c-w444-8ppv，經 ClosedXML 引入）、`System.Security.Cryptography.Pkcs` 9.0.13（中，GHSA-2fmv-rv2c-59x7） | 評估升版 | 待回報 |
| A6 | **排程觸發端點沒有驗證** | `Controllers/Schedule/ScheduleController.cs`（`[AllowAnonymous]`）、`Actions/ScheduleController.ExecuteJob.cs`、`Infrastructure/Auth/JobAuthPolicy.cs:39-43`、`appsettings.json` 的 `Auth:AnonymousControllers` | 只有 `source=Manual` 會檢查權限，其他值（含亂填）一律放行；另有未記載的 GET `api/Schedule/ExecuteJob?jobType=&source=`。任何能連到服務的人都能觸發 Booking 等排程。設計文件要求 Edi 來源需驗證，未實作；`DisableAuth` 的正式環境防護也未實作 | Edi 來源加驗證（token 或 IP 白名單）、移除或保護 GET 端點、非法 source 回 400 | 待回報 |
| A7 | 文件含不安全範例 | `docs/guides/MsgToLineBot.md:262-266`、`:88` | 簽章驗證直接 `return true`、以 `==` 比對簽章；本專案也沒有 LINE 功能 | 移除或標註為參考用 | 待回報 |
| A8 | Redis 連線字串含明碼密碼 | `appsettings.json` 的 `Redis:ConnectionString`（2026-12 新增） | 與 A1 同類：測試區 K8s 內網 Redis 的密碼以明碼寫在設定檔並進版控 | 移出設定檔；若正式區共用同一台 Redis，建議更換密碼 | 待回報 |

## B. 功能／規格落差

| # | 項目 | 位置 | 說明 | 建議 | 狀態 |
|---|------|------|------|------|------|
| B1 | TRH008 查訂單少讀欄位 | `Infrastructure/HttpClients/TRH008/Output/` | 台鐵規格（26.11.1）的座位明細有 `refundAmount`、`refundFee`、`actualRefundAmount`、`refundTime`、`exchangeTime`、`originalPsgrType`，程式未定義 | 確認是刻意不用還是漏接 | 待回報 |
| B2 | TRH009 多送欄位 | `Infrastructure/HttpClients/TRH009/Input/` | 送了規格沒有的 `extOrderNo` | 無害，可清理 | 待回報 |
| B3 | TRH101／102 殘留已廢除欄位 | `Infrastructure/HttpClients/TRH101`、`TRH102` | `isAvail`（26.6.11 移除）、`addonPriceSingle`（26.7.7 移除）；TRH101 Input 已註解，TRH102 Output 仍保留 | 清理 | 待回報 |
| B4 | repo 內台鐵規格過時 | `LionTech.InAPI.CENTCTRLAPI/docs/reference/TRH_TELEGRAM_SPEC.md` | 來源為 20260827 版；最新為 20261110（26.11.1）。舊版缺 TRH105、報表編號已改（TRH201~207 → 201/211/…/341）、10 月後檢核規則（S10120 等）未收錄 | 以新版更新 | 待回報 |
| B5 | 暫時解法：`extTxTime` 一律減 10 秒 | `Infrastructure/HttpClients/Core/ApiClientHelper.cs:85`、`:316` | 詳見下方〈B5 說明〉。新版規格已放寬時間檢核，可能可以移除；另有 log 與實際送出值不一致的副作用 | 在 SIT 實測移除後是否正常；不能移除則修正 log | 待回報 |
| B6 | 暫時解法：布林值字串全文取代 | `Infrastructure/HttpClients/Core/ApiClientHelper.cs:215` | 詳見下方〈B6 說明〉。台鐵回傳 `"true"`／`"false"` 字串，與規格不符；目前用全文字串取代處理，範圍過大 | 改用 JSON 轉換器只處理 bool 欄位，並向台鐵反映 | 待回報 |

### B5 說明：`extTxTime` 減 10 秒

**做了什麼**：每次呼叫台鐵前，`AdjustExtTxTime` 用反射找 Request 物件的 `extTxTime` 屬性，若存在就把時間往前調 10 秒再送出。會帶 `extTxTime` 的是 TRH001、002、003、005、007，呼叫端都是填 `DateTime.Now`（`TRH002Service.cs:61`、`BookingJob.cs:1055` 等）。

**為什麼加**：commit `c419f68`（2026-08-07）訊息為「**暫時** 解決 交易時間問題 待中華修正後移除」，程式註解寫「遠端 API 對 extTxTime 驗證邏輯有誤」。當時規格要求 `extTxTime`「需早於票務系統交易當下的系統時間」，我方送出當下時間，只要雙方時鐘有些微誤差（我方快幾秒），或同一秒內到達，就會被台鐵判定為「未早於」而拒絕。減 10 秒是用來吸收時鐘誤差。

**現況**：台鐵規格 26.10.11（2026-10-27）已改為「不得晚於票務系統交易當下系統時間 **5 分鐘以上**」，允許 5 分鐘內的誤差，**這個暫時解法可能已不需要**。

**副作用**：
1. **log 與實際送出值不一致**：`ApiCallLog.requestJson` 在調整前就序列化（`ApiClientHelper.cs:72`），記錄的是原始時間；實際加密送出的是減 10 秒後的值。對帳或向台鐵查詢時，雙方看到的時間會差 10 秒。
2. **會直接修改呼叫端傳入的物件**：若同一個 Request 物件被重複傳入 `PostAsync`（例如業務層自行重送），每呼叫一次就再減 10 秒，會累加。HttpClient 層的自動重試不受影響（重送的是同一份已加密內容）。

**建議**：先在 SIT 拿掉這段實測；若台鐵已修正就移除。若仍需要，改為在序列化 log 之前調整，並改成複製物件而不是直接修改。

### B6 說明：`"true"`／`"false"` 全文取代

**做了什麼**：解密台鐵回應後，對整段 JSON 字串做 `Replace("\"true\"", "true").Replace("\"false\"", "false")`，再反序列化。

**為什麼加**：commit `df27d57`（2026-07-30）「解決布林型別的轉換」。規格定義為 boolean 的欄位（例如 TRH105 的 `isCommonSta`、TRH102 的 `isPublish`、`isFeatured`），台鐵實際回傳的是字串 `"true"`／`"false"`。.NET 的 `System.Text.Json` 不會自動把字串轉成 `bool`，直接反序列化會丟 `JsonException`。

**問題**：取代範圍是整段文字，不分欄位：
1. 任何**字串欄位**的值剛好是 `"true"` 或 `"false"` 時，也會被改成布林值，導致該欄位反序列化失敗。例如備註、說明這類自由文字欄位。
2. 只處理全小寫，`"True"`、`"TRUE"` 不會被轉換。

**建議**：
1. 改用 `JsonSerializerOptions` 加一個自訂 `JsonConverter<bool>`，同時接受 JSON 布林值與 `"true"`／`"false"` 字串，只作用在 `bool` 型別的屬性，移除全文取代。
2. 向台鐵（中華電信）反映回傳型別與規格不符。

## C. Repo 維護

| # | 項目 | 位置 | 說明 | 建議 | 狀態 |
|---|------|------|------|------|------|
| C1 | `netpages` 誤 commit 成 gitlink | `LionTech.InAPI.CENTCTRLAPI/docs/netpages`（mode 160000，指向 `3ec48e6`） | 另一個 git repo 被 commit 進來但沒有 `.gitmodules`，clone 下來是空資料夾，其他人拿不到內容 | 移除 gitlink 並說明取得方式，或改成正式 submodule | 待回報 |
| C2 | `.vs/` 被納入版控 | `LionTech.InAPI.CENTCTRLAPI/.vs/`（10 個檔案，含 Copilot 索引 `.db`） | Visual Studio 個人暫存檔，每人開專案都會產生異動 | `git rm --cached` 並加入 `.gitignore` | 待回報 |
| C3 | 缺 `.gitattributes`，換行不一致 | repo 根目錄 | `.editorconfig` 規定 CRLF，但 index 內 567 檔為 LF、11 檔為 CRLF；非 Windows 開發者 clone 後全部顯示已修改 | 加 `.gitattributes`（如 `* text=auto`）統一 | 待回報 |
| C4 | 重複註冊 | `LionTech.InAPI.CENTCTRLAPI/Program.cs:118`、`:121` | `AddHttpClient<ITeamsWebhookNotifier, TeamsWebhookNotifier>()` 註冊兩次 | 刪除其一 | 待回報 |
| C5 | DB 匯出腳本缺 sequence | 測試站 dump（SSMS Generate Scripts） | 未含 `seq_Request`、`seq_Order`，但資料表 DEFAULT 會用到，照腳本建庫會失敗 | 匯出時勾選 Sequences，或在 repo 放建庫腳本 | 待回報 |
| C6 | 方案檔參考 repo 外的專案 | `LionTech.InAPI.CENTCTRLAPI.sln` | 含 `..\CENTCTRL\LionTech.EDIService.CENTCTRL`、`..\CENTCTRL\LionTech.EDIService.CENTCTRLExternal` 兩個不在本 repo 的專案，單獨 clone 後對 .sln 做 restore／build 會失敗（MSB3202） | 確認這兩個 EDI 專案是否還需要、放在哪個 repo；不需要則從 .sln 移除 | 待回報 |
| C7 | repo 內規範文件多處過時、互相矛盾 | `.github/`、`docs/guides/`、`docs/ai/` | 17 份中只有 3 份與程式相符；其中 `BaseRequest`、交易 `scopeName` 等錯誤會讓 Copilot 產出無法編譯的程式。完整清單見工作區 `docs/archive/REPO_DOCS_AUDIT.md` | 依盤點報告第二節優先修正 | 待回報 |
| C8 | 新增資料表未附建表 SQL | `Domain/Entities/TrhThrottleMetricsHistory.cs`（commit ee3be4f） | repo 只有實體與 Repository，沒有 DDL；其他環境（含新進開發者）無法從 repo 建出這張表 | 新增資料表時一併提交建表／異動 SQL | 待回報 |

## D. 需要提供／確認

| # | 項目 | 用途 | 狀態 |
|---|------|------|------|
| D1 | 私有 NuGet 套件：NuGet 快取中所有 `liontech.*`（至少 `LionTech.AspNetCore.InApi` 8.26.8.1、`LionTech.Utility` 1.24.3.2） | 離線開發機編譯 | 已收到（2026-11-27） |
| D2 | `E:\netpages` 資料夾內容或其 git repo 位址（**至少 `systemdomain.json`**：`LionTech.AspNetCore.InApi` 的 `AddInApiFramework` 啟動時必讀，缺檔即無法啟動） | `Settings:LayoutTempPath` | 已收到（2026-11-30） |
| D3 | 測試站 `ApiCallLog` 範例（每個 `transCode` 數筆成功／失敗的 `requestJson`、`responseJson`） | 校正 trh_mock 回應格式 | 待索取 |
| D4 | 台鐵 SIT 是否有來源 IP 白名單、白名單內容 | 開發機直連 SIT 時 TLS 可通但 HTTP 無回應 | 待確認 |
| D5 | SERP 測試區帳號 | 在可連公司網路的環境測真實 SSO | 待索取 |
