# 權限管理 前端規劃

前端專案 Railway（`/Users/jophiel/DATA/web/www/Lion/Railway/project_railway`）的權限實作依據。權限模型、範圍規則、管理規則與 API 以 [PERMISSION_PLAN.md](PERMISSION_PLAN.md) 為準，本文件只寫前端怎麼用。後端與管理 API 完成後才開始實作；開始時本文件的內容搬進 Railway（見第 9 節）。

## 1. 現況

| 項目 | 現況 | 位置 |
|---|---|---|
| 進站 | `AppBootstrap` 在畫面出現前備妥三項資料：使用者（`SerpSingleSignOn`）、代碼表、車站清單；任一項失敗就整頁顯示錯誤。這是全站唯一的 Context | `src/components/AppBootstrap.jsx` |
| 快取 | 使用者與代碼表、車站清單存 localStorage，12 小時過期；結構版本 `SCHEMA`（目前 3）。收到 401 清掉整包並整頁擋下 | `src/api/session.js`、`src/api/httpClient.js` |
| 路由與側欄 | `ROUTES`（路由表）與 `NAV`（側欄）集中在一個檔案；側欄只有「臺鐵假期」一組，進站預設到 `/tra/requests` | `src/router/routes.js`、`src/components/Sidebar.jsx` |
| 本人或同組 | `canOperate` 判斷申請人本人或主要組別相同（組別空值不算同組），不符合時按鈕停用、hover 提示「非本人與同TeamID無法操作」。用在需求明細的取消，以及訂購單明細的退票、檢視退票、更改票種、單張車票匯出、匯出全部 | `src/domain/applicant.js`；`design/DEVIATIONS.md` RQ21、OD22 |
| 403 | `httpClient` 把 403 歸類為 `forbidden`，錯誤訊息用後端的 `rDesc` | `src/api/httpClient.js` |
| 範圍 | Railway 的 `CLAUDE.md` §3 與 `PLAN.md` 寫「本次不做角色與權限分支」 | |

## 2. 取得權限

- 進站的登入改呼叫新版 `/api/v2/auth/login`：方法改為 POST、三個參數放 JSON 請求內容（舊版是 GET、網址參數），回應多 `userDeptID`（部門代號）。AppUser 中沒有這個員編（未登錄）時回 403、`rCode` `S4031`，不建立登入 cookie。
- 在 `AppBootstrap` 加第四項：呼叫 `/api/v2/permission/mine`（規格 `ApiSpec/Permission/PermissionMine.md`），取得權限代碼清單、我的部門（主要與額外）、是否為超級管理者。順序：SSO 成功後，與代碼表、車站清單併發。
- 取得失敗與其他三項相同：整頁顯示錯誤與重新載入鈕。
- 未登錄（AppUser 中沒有這個員編，PERMISSION_PLAN 2.2）：進站時 SSO 回 `rCode` `S4031`（前端錯誤物件的 `payload.rCode`），或任何新版 API 回 `S4031`（經舊版登入的 cookie，或登入後被管理者刪除），都是沒有權限使用此網站，整頁顯示說明頁，與 `AppBootstrap` 現有的「無法確認登入身分」同一種整頁擋下的寫法，不顯示側欄。說明內容待定（第 8 節）。
- 登入時更新 AppUser 失敗由後端視同登入失敗（SSO 回 500），前端照現有 SSO 失敗的處理顯示。
- 權限放進 `BootstrapContext`，另加一個取用函式（例如 `usePermissions()`），與 `useUser()` 同一種寫法。
- 快取與更新時機：
  - 從入口進站（網址帶進站參數）一律重取。
  - 權限與使用者一起存 localStorage，但有自己的時間戳，1 小時過期。重新整理或新分頁時，未過期就用快取，過期就重取。
  - 分頁開著、沒有重新整理時不檢查過期。
  - 任何請求收到 403、`rCode` `S4030`（沒有權限）時立刻重取權限並更新畫面（側欄、按鈕跟著變）；只重取權限，不重送被擋下的請求。`S4031` 照上面未登錄的處理，整頁擋下。
  - 在管理頁儲存角色後重取自己的權限：admin 可以修改自己擁有的網站角色、一般使用者的權限（PERMISSION_PLAN 第 4 節）。
  - 快取結構改變，`session.js` 的 `SCHEMA` 要遞增。
- 前端的權限只用來決定畫面顯示。新版 API（`/api/v2/...`）由後端每次請求檢查權限，前端的權限舊了只會讓畫面顯示不準，不會讓人做到沒權限的事。
- 舊版 API 不檢查權限，也不修改（PERMISSION_PLAN 5.3）。呼叫舊版 API 的功能只靠前端隱藏與停用，各 API 改寫新版後才由後端檢查。兩支報表匯出（`ExportReport`、`ExportDailyReportCsv`）仍由後端設定檔的白名單決定：在管理頁給白名單外的人報表匯出權限，按鈕會顯示，但匯出會被後端擋下。

## 3. 權限判斷

放在 `src/domain/`，寫成普通函式（不 import React），可直接單元測試。

- 有沒有某個權限：權限代碼在 PermissionMine 回傳的清單內。清單已排除沒有前置權限的項目，前端不另外判斷前置權限。權限代碼集中定義在一個檔案，畫面不寫字串常值。
- 範圍判斷取代 `canOperate`，以部門代號判斷（PERMISSION_PLAN 2.2），輸入：本人權限代碼、同部門權限代碼、單據的申請人員編與部門、登入者員編與我的部門。單據的部門取自 API 回傳的申請人部門代號 `applicantDeptId`（PERMISSION_PLAN 第 8 節）；只有新版 API 會回傳，舊版 API 沒有這個欄位。車位需求列表與需求明細因此改呼叫新版 `/api/v2/request/list`、`/api/v2/request/detail`（目前呼叫舊版 `QueryRequestList`、`QueryRequestDetails`），新版不再回傳 `applicantTeamId`，其他欄位的差異改呼叫前先比對規格。
  - 先看同部門：有同部門權限、且單據部門在我的部門內，允許，申請人是不是本人都一樣。部門空值不算同部門。
  - 不符合上一項、但申請人是本人：看本人權限。
  - 其他：不允許。
- 回傳不只是「可不可以」，要分出下列結果，供第 5 節決定隱藏、停用與提示文案：
  - 允許。
  - 本人與同部門權限都沒有：隱藏。
  - 單是本人的，沒有本人權限，也沒有以同部門權限通過：停用。
  - 單是同部門其他人的，但沒有同部門權限：停用。
  - 單不是本人也不在我的部門內：停用。
- 呼叫舊版 API 的按鈕（取消需求單、退票、換票改寫新版之前），前端照樣以部門判斷顯示。退票、換票、車票匯出的舊版後端沒有範圍檢查（PERMISSION_PLAN 5.3）；取消需求單的舊版後端以組別檢查，與部門判斷不一致，見第 8 節第 2 項。
- 過渡期：畫面用的 API 還沒回傳申請人部門代號時（目前是訂購單明細，它還沒有新版，舊版回傳 `applicantTeamId`），範圍判斷的「單據部門在我的部門內」改用現有 `canOperate` 的同組判斷（申請人組別與登入者主要組別相同，空值不算），其餘規則不變（先看同部門權限、再看本人權限，只是同部門改成同組）。API 回傳部門代號後，該畫面改用部門判斷。這個切換集中在範圍判斷函式的輸入，畫面不各自處理。

## 4. 側欄與路由

- `ROUTES`、`NAV` 每一項加上需要的權限（讀權限）。
- 側欄：沒有權限的項目不顯示；一組裡一項都不顯示時，整組不顯示。
- 「車位需求」底下有「查詢餘座」「訂購單」兩個子項目。只有子項目的權限、沒有 `request.read` 時，父項目照常顯示但不可點（只能展開收合），子項目照權限顯示。
- 麵包屑（`crumbs`）指向沒有權限的頁面時，顯示成文字、不做連結。例如有 `seat.query` 沒有 `request.read` 的人，在查詢餘座頁看到的「車位需求」不可點。
- 直接輸入網址進到沒有權限的頁面：顯示「沒有權限」頁，不導走（網址留著，使用者知道是哪一頁）。
- 進站預設頁：有 `request.read` 到「車位需求」；沒有就到側欄第一個有權限的頁面；一頁都沒有就顯示「沒有權限」頁。

| 路由 | 需要的權限 |
|---|---|
| `/tra/requests` | `request.read` |
| `/tra/requests/new` | `request.operate.self` |
| `/tra/seat-query` | `seat.query` |
| `/tra/orders`、`/tra/orders/:reqOrdrNo` | `order.read` |
| `/tra/orders/:reqOrdrNo/refund`（退票申請） | `order.read`，進頁後依第 5 節判斷能不能送出 |
| `/tra/orders/:reqOrdrNo/change-ticket` | `order.read`，進頁後依第 5 節判斷能不能送出 |
| `/tra/product`、`/tra/product/view` | `product.read` |
| `/tra/product/new`、`/tra/product/edit` | `product.operate` |
| `/tra/sales-report`、`/tra/sales-report/transactions/:id` | `report.read` |
| 管理頁（第 6 節） | 各自的管理讀權限 |

## 5. 按鈕

- 沒有這個功能的任何權限：隱藏按鈕。
- 有權限、但這張單不在範圍內：停用並 hover 提示（沿用 RQ21、OD22 的停用加提示寫法），文案依第 3 節的結果：

| 情況 | 提示 |
|---|---|
| 單是本人的，沒有本人權限，也沒有以同部門權限通過 | 沒有本人單據的操作權限 |
| 單是同部門其他人的，沒有同部門權限 | 沒有同部門單據的操作權限 |
| 單不是本人也不在我的部門內 | 非本人或同部門的單據，無法操作 |

  車票匯出的按鈕把「操作」換成「匯出」。
- 車票狀態等業務規則擋下的，照現有規則顯示，不受影響。

| 畫面 | 按鈕 | 權限 | 範圍 |
|---|---|---|---|
| 車位需求 | 建立需求單 | `request.operate.self` | 不分範圍 |
| 車位需求 | 查詢餘座 | `seat.query` | |
| 車位需求 | 複製（列表與複製對話框） | `request.operate.self`；原單申請人不是本人時另需 `request.operate.dept` | 原單 |
| 需求明細 | 取消需求 | 本人 `request.operate.self`、同部門 `request.operate.dept` | 主要＋額外部門 |
| 需求明細 | 訂購單明細 | `order.read` | |
| 查詢餘座 | 依此建立需求單 | `request.operate.self` | 不分範圍 |
| 訂購單明細 | 退票、檢視退票、更改票種 | 本人 `order.operate.self`、同部門 `order.operate.dept` | 主要＋額外部門 |
| 訂購單明細 | 單張車票匯出、匯出全部 | 本人 `ticket.export.self`、同部門 `ticket.export.dept` | 主要＋額外部門 |
| 產品審核 | 新增產品提案、編輯、複製、刪除暫存 | `product.operate` | 不分範圍 |
| 銷售報表 | 匯出 … Excel（月報表、季報表、月退票明細）、匯出 … CSV | `report.export` | |

- 收到 403、`S4030`：顯示後端回的「沒有權限」，與其他錯誤相同的顯示方式，並依第 2 節重取權限。
- 車票匯出（單張與匯出全部）：後端新版（v2，要登入）完成後，前端改呼叫它（`src/api/endpoints.js` 的 `eTicket`）；在那之前照舊呼叫免登入的 `GetETicket`，範圍只靠前端判斷（PERMISSION_PLAN 5.4）。

## 6. 管理頁

側欄在「臺鐵假期」之後新增一組「系統管理」，三頁各自依管理讀權限顯示。原型沒有這三頁，版面與文案由我方決定，用設計系統既有元件，記入 Railway 的 `design/DEVIATIONS.md`。

| 頁面 | 讀權限 | 操作權限 | 內容 |
|---|---|---|---|
| 角色管理 | `admin.role.read` | `admin.role.operate` | 角色列表（名稱、說明、種類、成員數）；新增、編輯、刪除角色 |
| 使用者管理 | `admin.user.read` | `admin.user.operate` | 使用者列表（員編、姓名、部門、角色），篩選與分頁；設定使用者的角色與額外部門 |
| 異動紀錄 | `admin.audit.read` | | 依時間區間、操作者、對象篩選並分頁 |

API（規格在後端 repo 的 `ApiSpec/`，路徑都是 `/api/v2/...`）：

| 頁面 | API |
|---|---|
| 角色管理 | `permission/definitions`、`role/list`、`role/save`、`role/delete` |
| 使用者管理 | `user/list`、`user/save`、`user/delete`、`dept/list`、`role/list`（角色選單） |
| 異動紀錄 | `audit/list` |

角色管理：

- 權限勾選依 `permission/definitions` 回傳的分組與排序顯示，網站角色與一般使用者用 `sitePermissions`，管理角色用 `adminPermissions`。勾選時一併勾它的 `prerequisite`（前置的前置也一併勾，例如勾 `admin.user.operate` 會勾 `admin.user.read` 與 `admin.role.read`），取消時一併取消直接或間接以它為 `prerequisite` 的權限。
- 新增時選角色種類：網站角色（0），超級管理者另可選管理角色（10）。修改時不能更改種類。一般使用者（1）可以修改權限。
- 新增、編輯、刪除鈕由前端依 `permission/mine` 與 `role/list` 的欄位判斷（後端寫入時照樣檢查，判斷錯了會收到業務錯誤）：
  - 沒有 `admin.role.operate`：不顯示新增、編輯、刪除，只能檢視。
  - 管理角色（`roleType` 10）：不是超級管理者（`permission/mine` 的 `isSuperAdmin`）時唯讀檢視，刪除鈕停用。
  - 一般使用者（`roleType` 1）：可以編輯，不顯示刪除鈕。
  - `memberCount` 大於 0：刪除鈕停用並提示「角色還有成員，不能刪除」。
- 角色列表不出現超級管理者角色（`role/list` 不回傳）。
- 儲存角色後重取自己的權限（第 2 節）。

使用者管理：

- 篩選：員編、姓名（部分符合）、部門（主要或額外）、角色；分頁大小 10/20/50/100。
- 「登錄使用者」：輸入員編、選角色與額外部門後儲存，不帶版本；員編不檢查是否存在，後端轉成大寫。員編已登錄時後端回 `B9011`「員編已登錄過」，照其他業務錯誤顯示訊息。還沒登入過的人姓名、部門為空、最後登入時間為 null。
- 登錄、修改、刪除鈕由前端依 `permission/mine` 與 `user/list` 的欄位判斷（後端寫入時照樣檢查）：
  - 沒有 `admin.user.operate`：不顯示登錄、修改、刪除，只能檢視。
  - 自己那一列（`userId` 與 `permission/mine` 的 `userId` 相同，不分大小寫）：修改停用並提示「不能修改自己的角色與部門」，刪除停用並提示「不能刪除自己」。
  - `roles` 含超級管理者角色（`roleType` 100）的列：修改、刪除停用並提示「不能修改超級管理者」。列表照常顯示這個角色名稱。
- 角色選單來自 `role/list`。不是超級管理者時，管理角色（`roleType` 10）不能勾選或取消：使用者原本有的管理角色顯示為已勾選且停用，儲存時照原樣送回（`roleKeys` 整份取代，少送會被後端以 B9005 擋下）。也不能刪除擁有管理角色的使用者：刪除鈕停用並提示。
- 部門清單：進入使用者管理頁時呼叫一次 `dept/list` 並保存，在頁面內重複使用（`user/list` 的主要部門與額外部門都只回傳代號）。
  - 列表的部門名稱：以代號對照部門清單（含已停用的部門）；對不到時只顯示代號。只有列表會顯示已停用的部門。
  - 額外部門選單與部門篩選：只列 `active` 為 true 的部門。使用者原本有的停用部門不列出，所以儲存時不會送回，後端整份取代後就移除了。
  - 額外部門最多選 3 個（超過時後端回 400「額外部門代號最多 3 筆」）；指派停用或不存在的部門，後端回 `B9009`「部門不存在或已停用」。
  - 不同代號可能同名，選項顯示代號與名稱。
- 刪除使用者：確認對話框後呼叫 `user/delete`。被刪除的人之後登入會收到 `S4031`。

異動紀錄：

- 篩選：起迄日（必填，最長 366 天，迄日不可早於起日，前端先檢查）、操作者員編、對象（角色名稱或員編，完全相符）、異動種類（AuditAction：1 新增角色、2 修改角色、3 刪除角色、4 設定使用者、5 刪除使用者）。
- 列表：時間、操作者（員編與姓名）、種類、對象；展開顯示異動前後。`before`、`after` 是 JSON 文字，新增時 `before` 為 `""`、刪除時 `after` 為 `""`，前端解析後並列顯示差異。內容照原值顯示（角色名稱、權限代碼、部門代號）：這頁只要求 `admin.audit.read`，不另呼叫需要其他權限的 `permission/definitions`、`dept/list` 對照名稱。

寫入共通：

- 儲存、刪除時原樣帶回列表給的 `version`（角色是字串，使用者是整數）。
- 業務錯誤是 HTTP 422、`rCode` `B9001`～`B9011`，`rDesc` 是可直接顯示的訊息。`B9001`（資料已被他人修改）與 `B9010`（角色不存在）顯示訊息後重新載入列表。
- 送出期間按鈕停用，避免重送；與 Railway 現有的寫入操作相同做法。

## 7. 測試

- 單元測試：第 3 節的權限判斷與範圍判斷，每個分支（本人、同部門、本人的單只有同部門權限、額外部門、部門空值、過渡期的組別判斷）；權限勾選的前置連動。
- 開發與測試接後端主程式：權限相關的 API 都是 v2（`auth/login`、`permission/mine`、管理 API，規格在後端 repo 的 `ApiSpec/`），mock_server 不加這些 API。開發後端的人經 vite proxy 的 `/api/v2` 分流轉到本機主程式，其他 API 轉到 mock_server；只做前端的工程師兩條 proxy 規則都轉到測試主機（後端 `docs/STRANGLER_PLAN.md` 5.3）。
- 測試不同權限組合：以超級管理者登入，在管理頁建立角色、登錄測試用員編並指派。本機的 serp_mock 接受任何員編登入；測試主機要用能登入該環境 SERP 的帳號，員編須先登錄在測試主機的 AppUser。測試主機的角色資料是共用的，測試時用各自建立的角色。
- E2E：不同權限組合下的側欄、預設頁、沒有權限頁、各按鈕隱藏或停用；管理頁的新增、編輯、刪除、衝突、不能修改自己。

## 8. 待確認

| # | 項目 | 說明 |
|---|---|---|
| 1 | 未登錄說明頁的內容 | 第 2 節，AppUser 中沒有這個員編時整頁顯示的說明文字 |
| 2 | 取消需求單的範圍判斷 | 取消呼叫舊版 `CancelRequest`，它的後端只允許申請人組別與登入者組別相同的單，前端以部門判斷時兩者會不一致（同部門不同組：按鈕可按但被後端擋下；同組不同部門：後端允許但按鈕停用）。改寫新版 `CancelRequest` 時決定 |

## 9. 開始實作時搬進 Railway

- `CLAUDE.md` §3、`PLAN.md` 範圍：刪掉「本次不做角色與權限分支」。
- `project_railway/vite.config.ts`：proxy 加 `/api/v2` 轉主程式的規則（後端 `docs/STRANGLER_PLAN.md` 5.3）；`package.json` 加一個舊 API 轉 mock_server、v2 轉主程式的開發指令，以及一個兩者都轉測試主機的開發指令。`DEV_SETUP.md`、`mock_server/README.md` 寫上兩種開發方式各自要先準備的後端服務或測試主機帳號。
- `PLAN.md`：本文件第 2～5 節的架構決策（權限取得與快取、判斷函式的位置、隱藏與停用規則、側欄規則）。
- `design/DEVIATIONS.md`：改寫 RQ21、OD22 的按鈕規則與停用提示文案（我方）；新增管理頁三頁的版面與文案（我方）。
- `notes/`：管理頁各頁的 note。
- 照 Railway 的 Git 規則，從 `develop` 切 `feature/<名稱>`。
