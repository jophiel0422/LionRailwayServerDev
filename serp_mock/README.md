# serp_mock — SERP SSO 驗證假服務

本機離線開發用，取代 `https://userp.liontravel.com/Home/SSOLoginAuthorizationResult`，讓 CENTCTRLAPI 的
`GET /api/Common/SerpSingleSignOn` 走完整登入流程（發 Cookie、寫 ApiCallLog）。

## 啟動

```bash
dotnet run serp_mock/app.cs
```

預設 `http://127.0.0.1:6705`；要換位址設環境變數 `SERP_MOCK_URL`。

> 也可用 `/mock`（Claude Code 對話）或 `./tools/mock.sh [up|down|status|logs] [all|serp|trh]` 在背景開關，log 在 `_logs/`。

## CENTCTRLAPI 端設定

```
SerpVerification:BaseUrl = http://127.0.0.1:6705/Home/SSOLoginAuthorizationResult
```

## 行為

| 情境 | 回應 |
|------|------|
| `UserID` 在 `users.json` 的 `users` 內 | `IsAuthorized: "Y"` + 該使用者資料 |
| 其他 `UserID` | `IsAuthorized: "Y"` + `default`，姓名／信箱自動帶入 UserID |
| `SessionID` 在 `rejectSessionIds`（預設 `invalid`），或缺 `UserID`／`SessionID` | `IsAuthorized: "N"`（測登入失敗） |

`users.json` 每次請求重新讀取，修改後不用重啟。

## 登入範例

先啟動 serp_mock 與 CENTCTRLAPI，再開：

```
http://127.0.0.1:6704/api/Common/SerpSingleSignOn?userId=007257&systemId=CENTCTRLAP&sessionId=local
```
