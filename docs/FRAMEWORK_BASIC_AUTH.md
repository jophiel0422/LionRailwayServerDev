# 框架的 Basic 驗證

決定給其他部門呼叫的端點用什麼驗證時（STRANGLER_PLAN Q14、NEW_ARCHITECTURE Q4）參考。2026-12-11 反組譯 `LionTech.AspNetCore.InApi` 8.26.8.1 查得。前端網頁用的端點不用 Basic（NEW_ARCHITECTURE D8）。

## 檢查方式

- 環境為 `Development` 時用 `IgnorePermissionHandler`，一律放行；其他環境用 `PermissionHandler`，會實際檢查。
- 檢查方式：以 GET 呼叫 infra 平台 `v1/validation/sys/apifun/isauthorize`，帶 `ClientSysID`（請求網址參數）、`APISysID`（設定 `SystemID`）、controller 名稱、action 名稱、來源 IP；回應為 `false` 即不通過。前端每個請求都帶 `ClientSysID=CENTCTRLRTAP`。
- Minimal API 用框架的 `PermissionEndpointFilter`，名稱取自端點上的 `AuthorizeEndpoint(controllerName, actionName)`。

## 端點加上 Basic 的影響

- `Centctrl.Api` 要加參考 `LionTech.AspNetCore.InApi`，並依賴主程式呼叫 `AddInApiFramework()` 註冊的服務（P9 的例外）。
- 擋下時回 `Results.Unauthorized()`（401、沒有外框），前端會當成登入逾時而登出；與舊端點相同，但不符合 `envelope.md`。
- endpoint filter 先於 `ApiPipeline` 的登入檢查執行。
- 每支端點要宣告與舊版相同的 controller／action 名稱，才能沿用 infra 的登記；舊版沒有的新 API 要先在 infra 登記。
- 本機與測試是 `Development`，filter 一律放行，實際檢查只能在測試區驗證。
