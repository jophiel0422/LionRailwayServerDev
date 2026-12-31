# 公司套件的資安問題

CENTCTRLAPI 主程式依賴公司共用套件（`LionTech.AspNetCore.*`、`LionTech.Utility`）。這份記錄這些套件造成的資安問題，供回報團隊與架構組。每項標明依據（本機實測／讀套件 IL／讀程式）與影響，供對方自行核對。

新架構 `Centctrl.Api` 不參考 `LionTech.AspNetCore.InApi`，但在主程式內執行，仍共用主程式套用的 log、授權與連線字串解密；下列問題對新舊版都成立，除非另有說明。

套件版本（`LionTech.InAPI.CENTCTRLAPI.csproj` 與傳遞相依）：`LionTech.AspNetCore.InApi` 8.26.8.1、`LionTech.AspNetCore.WebApi` 8.24.12.3、`LionTech.AspNetCore.Log` 8.24.12.1、`LionTech.AspNetCore.Utility` 8.24.12.1、`LionTech.Utility` 1.24.3.2。

驗證環境：本機 macOS，.NET 10，以測試專案重現。正式區的實際行為取決於環境變數（`ASPNETCORE_ENVIRONMENT`）、網路與 log 收集方式，標為「待確認」的項目請在測試區複核。

## S1 請求與回應 log 記錄完整登入 cookie 與憑證

依據：讀 IL（`LionTech.AspNetCore.InApi` 的 `RequestResponseLogFormatHandler`、`LionTech.AspNetCore.WebApi` 的 `ConsoleRequestResponseLogFormatHandler`、`RequestLogMiddleware`、`ResponseLogMiddleware`），並以測試專案在 Development 與 Production 兩種環境實際呼叫驗證。

`AddInApiFramework()` 自動註冊請求/回應 log。每個請求記錄一筆，內容包含請求標頭、請求內容、查詢字串、回應標頭、回應內容、狀態碼、耗時。

記錄的標頭沒有過濾，因此含有憑證：

- 回應的 `Set-Cookie`：登入（SerpSingleSignOn／新版 auth/login）成功時，回應帶 `Set-Cookie: CENTCTRL.Auth=...`，完整的登入 cookie 值會寫進 log。cookie 快到期自動續期時（任何 API 的回應），也會再帶一次新的 cookie。
- 請求的 `Cookie`、`Authorization`：呼叫端送來的憑證。
- 查詢字串中的 `sessionId`：SerpSingleSignOn 的登入憑證在網址參數，會被完整記錄。

實測（Production 環境，以占位值呼叫）：200 回應的 log 確實含 `Set-Cookie: CK=<完整值>`；請求的 `Cookie`、`Authorization`、請求內容中的 `sessionId` 也都原文記錄。

log 的去向依環境不同（讀 IL 確認）：

- `ASPNETCORE_ENVIRONMENT=Development`：輸出到 console（標準輸出）。
- 其他環境：送公司 log 佇列，Kafka（連線字串設定鍵 `ConnectionStrings:LionTechLogKafka`，topic `InApiLog:queue`）與 Redis（`ConnectionStrings:LionTechLogRedis`）。這兩個連線字串本身以 S3 的 DES 方式加密存放。

影響：看得到 log 的人（console、容器 log、Kafka/Redis、以及後續匯整 log 的系統）可取得登入 cookie，在有效期內冒用該使用者，不需要密碼。登入 cookie 初始有效 8 小時且可持續續期，登出只清除瀏覽器端的 cookie、不使已外流的 cookie 失效（`DbPrincipalValidator.IsStillValidAsync` 目前一律回有效，見 NEW_ARCHITECTURE D8 末段）。`HttpOnly`、`Secure` 等 cookie 屬性防的是瀏覽器端竊取，擋不住從 log 外流。

主程式有一個 `LogProduceHandlerInterceptor`（`Infrastructure/Logging/`）可改寫 log，但目前在 `Program.cs` 被註解停用（註解寫「因會破壞 SRE 組的格式」），且它只處理二進位內容的省略，沒有遮蔽憑證。

## S2 Basic／ClientSysID 可偽造，不是資安控制

依據：讀 IL（`PermissionHandler`、`InfraService.GetValidateSystemAPIFun`、`LionTech.AspNetCore.Utility` 的 `HttpContextExtensions.GetClientIPAddress`），並以測試專案接上假的 infra 平台實測。

公司套件的「Basic」驗證（非帳號密碼，是檢查呼叫端系統）在非 Development 環境以 `PermissionHandler` 向 infra 平台 `GET v1/validation/sys/apifun/isauthorize` 查詢，帶 `ClientSysID`（網址參數）、`APISysID`、controller／action 名稱、來源 IP。三個可被呼叫端影響的環節都能偽造：

- 來源 IP 由 `GetClientIPAddress()` 取得，它直接讀 `X-Real-IP`、`X-Forwarded-For`、`HTTP_X_ORIGINAL_FORWARDED_FOR` 標頭，不限制信任來源（讀 IL 確認）。實測：帶 `X-Real-IP: 10.9.9.9` 即讓 infra 查詢以該 IP 進行。主程式雖另以 `UseForwardedHeaders` 限制信任網段來還原 `RemoteIpAddress`，但這個套件方法不走那條路，仍直接採信標頭。
- infra 查詢字串是字串相接、未做 URL 編碼（讀 IL 確認），可從 `ClientSysID` 注入其他參數。實測：`ClientSysID=A%26IpAddress%3D10.9.9.9%23`（即 `A&IpAddress=10.9.9.9#`）會讓送給 infra 的查詢字串被竄改，插入偽造的 `IpAddress` 並以 `#` 截斷後段。
- `ClientSysID` 本身：前端固定帶 `CENTCTRLRTAP`，寫死在前端 JS（`Railway/project_railway/src/api/httpClient.js`），任何人可見。

此外（讀 IL）：infra 平台回應只要不是字串 `false`（忽略大小寫）就視為通過；無法解析或非 2xx 時 `PermissionHandler` 回 `Fail`（擋下）。實測與此一致。

影響：Basic 不能作為登入 cookie 外流時的額外防線。拿到外流 cookie 的人經前端網域呼叫（或自行偽造 IP／ClientSysID）即可通過。這與 NEW_ARCHITECTURE D8「前端帶的 ClientSysID 對瀏覽器呼叫不增加保護」的既有結論一致，這裡補上可主動偽造 IP 與注入參數的部分。

## S3 連線字串以 DES 加密，金鑰硬編碼在套件內

依據：讀 IL（`LionTech.Utility.Security.Encrypt`／`Decrypt`）。

連線字串（`CENTCTRLAPI:connectionString`）、Kafka／Redis log 連線字串都以 `Security.Decrypt` 解密。該方法用 `DESCryptoServiceProvider`，金鑰與 IV 是寫死在套件內的 ASCII 字串。

影響：DES 是已淘汰的弱加密（56 bit 金鑰），且金鑰隨套件散佈。任何取得套件的人可解開所有以此加密的連線字串，取得 DB、Kafka、Redis 的連線資訊。這是混淆，不是真正的加密。已記在 `TEAM_REPORT.md` A4。

## S4 傳遞相依的套件有已知弱點

依據：`dotnet restore`／`dotnet nuget why` 的 NU1902／NU1903 警告，與相依關係圖。

經公司套件與其他套件傳遞引入、目前有公告弱點的版本：

| 套件 | 版本 | 嚴重度 | 引入路徑 |
|---|---|---|---|
| AutoMapper | 16.2.0 | 高 | 專案直接參考 |
| System.IO.Packaging | 8.0.0 | 高 | ClosedXML → DocumentFormat.OpenXml |
| System.Security.Cryptography.Pkcs | 9.0.13 | 高／中 | Microsoft.Data.SqlClient（含經 `LionTech.AspNetCore.WebApi`） |
| Newtonsoft.Json | 9.0.1 | 高 | `LionTech.Utility` 相依（專案本身另指定 13.0.1） |
| OpenTelemetry.Api、OpenTelemetry.Exporter.OpenTelemetryProtocol | 1.10.0 | 中 | `LionTech.AspNetCore.InApi` |

升版部分受公司套件綁定的版本限制，需與架構組一起評估。已記在 `TEAM_REPORT.md` A5。

## S5 稽核 log 的來源 IP 可被偽造

依據：同 S2，`GetClientIPAddress()` 直接採信 `X-Real-IP`／`X-Forwarded-For`／`HTTP_X_ORIGINAL_FORWARDED_FOR` 標頭。

主程式在 S1 的 log 與來源 IP 診斷 log 都用這個方法記錄來源 IP。呼叫端可自訂這些標頭，使 log 記下任意來源 IP。

影響：稽核或追查時，log 中的來源 IP 不能作為可信證據。正式區是否在反向代理層覆寫或清除這些標頭，待確認。

## 建議（供團隊評估，非本專案待辦）

1. S1 是最優先：在公司套件層過濾 log 的 `Set-Cookie`、`Cookie`、`Authorization` 標頭與 `sessionId`，換成遮蔽值。因多個系統共用此套件，由套件處理一次較完整。短期可先限制誰能看 log，並確認保留期限。
2. S1 修好後，評估更換登入 cookie 的加密金鑰（DataProtection），使已寫入 log 的 cookie 全部失效（所有人需重新登入一次）。
3. S3：改用正式的機密管理（環境變數或機密保管服務）存連線字串，或至少改用現代加密與不隨套件散佈的金鑰。
4. S2／S5：若要以來源 IP 作為判斷依據，須在可信的反向代理層設定並清洗 `X-Forwarded-For`，且修正 infra 查詢字串的參數編碼。在修正前，不要把 Basic／IP 當作安全邊界。

## 範圍說明

- `/metrics`（Prometheus）端點在測試專案中免登入可取得，含 controller／action／狀態碼等標籤。主程式另有 `MonitoringAccessGuardMiddleware` 以 IP 白名單與共用帳密保護部分監控頁，但其清單未含 `/metrics`。正式區是否另在閘道層擋 `/metrics`，待確認。
- 以上只涵蓋公司套件造成的問題。舊程式本身的資安問題見 `CODE_REVIEW_ISSUES_20261127.md`、`RECHECK_20261203.md`。
