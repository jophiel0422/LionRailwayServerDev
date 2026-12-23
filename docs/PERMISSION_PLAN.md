# 權限管理規劃

- 建立：2026-12-07
- 狀態：後端完成（2026-12-15）：AppUser、Role、AppUserRole、AppUserDept、PermissionAuditLog 與初始資料腳本、新版登入（`auth/login`）、權限核心、管理用 API（第 6 節）。舊端點不做權限檢查（5.3）。前端依 [PERMISSION_FRONTEND_PLAN.md](PERMISSION_FRONTEND_PLAN.md)。
- 範圍：後端（`server_repo/Centctrl.Api`）與管理用 API。前端（Railway 專案）在後端與管理功能完成後另行處理，本文件只列出前端會用到的介面。
- 程式位置：舊程式相對於 `server_repo/LionTech.InAPI.CENTCTRLAPI/`，新程式相對於 `server_repo/Centctrl.Api/`。

---

## 1. 現況

| 項目 | 現況 | 位置 |
|---|---|---|
| 登入 | `SerpSingleSignOn` 呼叫 SERP 驗證，取得員編、姓名、email、單位、組別，寫入登入 cookie 的 claims；沒有角色，不讀寫任何使用者資料表 | `Application/Services/SerpVerification/SerpSingleSignOn.cs` |
| 使用者、角色、權限資料表 | 沒有。員工資料只有外部提供的 `opagm20`（員編 `stfn_stfn` varchar(20)，`stfn_sts = 0` 為有效員工） | 本機 DB |
| 功能權限 | 只有零散的設定檔白名單：`ExportReport`、`ExportDailyReportCsv` 檢查 `ExportReportAuth:AllowedUserIds`；排程手動觸發檢查 IP 與員編白名單 | `Controllers/Report/Actions/ReportController.ExportReport.cs:20`、`ReportController.ExportDailyReportCsv.cs:20`、`Infrastructure/Auth/JobAuthPolicy.cs` |
| 本人或同組 | 前端以 `canOperate` 停用按鈕（申請人本人，或與申請人同組；組別空值不算同組）。舊程式後端只有取消需求單檢查，且只比對登入者的主要組別；退票、換票、下載電子車票的後端沒有檢查 | 前端 `domain/applicant.js`；`Application/Services/Request/CancelRequestService.cs:66` |
| 新程式的授權 | `ApiPipeline` 檢查登入，並合併端點宣告的具名政策；回 403「沒有權限」（S4030） | `Shared/Http/ApiPipeline.cs` |
| 舊程式的驗證 | 前端用的端點標 `[Authorize]`，預設政策要求公司框架的 Basic（網址參數 `ClientSysID`）與 SSO 登入 cookie 都通過；給其他系統呼叫的端點標 `[Authorize(Policy = "ExternalSystemCaller")]`，只要求 Basic、不需要登入 cookie；免驗證的端點標 `[AllowAnonymous]`。另有全域 `AuthorizeFilter`（`MvcOptions.Filters`） | `Program.cs`（`AddAuthorization`、`Configure<MvcOptions>`）、`Infrastructure/Auth/RequireAllAuthenticationSchemesRequirement.cs` |
| 前端使用但不需登入的端點 | `api/Tickets/GetETicket` 標 `ExternalSystemCaller`：不需要登入 cookie，另供外部系統使用；業務層再以 `IExternalCallerAuthPolicy` 檢查 IP 與呼叫者員編白名單（設定 `ExternalApi`）。`api/Common/GetFile` 標 `[AllowAnonymous]`，也用來下載 EDI 產生的週報 CSV。兩者都沒有登入者，後端無法檢查權限 | `Controllers/Tickets/Actions/GetETicketController.cs`、`Infrastructure/Auth/ExternalCallerAuthPolicy.cs`、`Controllers/Common/Actions/CommonController.GetFileController.cs:16`；工作區 `docs/STRANGLER_PLAN.md` 附錄 A |
| 部門資料 | 部門清單在 `osm01`（2026-12-22 起取代 `pstbm20`，由 `Centctrl.Api/Database/202612221030_create_osm01.sql` 建立並放入資料）：部門為 `osm01_category = 'DEPT' AND osm01_culture = 'zh_tw'`，代號 `osm01_no`（varchar(10)）、名稱 `osm01_name`、排列順序 `osm01_sorted`，`osm01_data_status = 'Y'` 為使用中。人員的部門在 `psppm01`：員編 `pp01_stfn`（主鍵，varchar(20)）、部門代號 `Pp01_dept`（varchar(15)），對到 `osm01.osm01_no`。`psppm01` 的 389 個部門代號有 255 個在 `osm01` 中，其餘找不到；也有人員的部門是空值 | 本機 DB（2026-12-11 dump）、osm01 建表 SQL |
| 組別代碼 | 建立需求單時，舊程式把登入者的組別（SERP 給的）寫入 `Request.applicantTeamId`（nvarchar(10)） | `Application/Services/Request/CreateRequestService.cs:253` |

## 2. 權限模型

- 權限依頁面分「讀」與「操作」。會檢查本人或同部門的操作，另拆成「本人」與「同部門」兩個權限，「本人」管申請人是自己的單，不論單據部門；「同部門」管單據部門在我的部門內的單，含自己的單（判斷見 2.2）。
- 權限分兩類：網站權限（使用網站功能）與管理權限（使用管理頁）。兩類各自編號，存在 Role 的不同欄位。
- 權限定義在程式中（兩個 C# `[Flags]` enum 與說明：代碼、名稱、分組、前置權限），不建權限資料表。
- 每類權限存成一個 BIGINT 位元值，只用第 0～62 位（BIGINT 有正負號）。某一類超過 63 個權限時再加欄。
- 位元一旦使用就永不重用：權限廢除後該位保留，避免舊資料中的 1 變成新權限。用單元測試鎖定每個權限的位元位置。
- 對外（API、異動紀錄）一律用權限代碼與名稱，不輸出位元值。

### 2.1 權限清單

網站權限（`Role.sitePermissions`）：

| 位元 | 代碼 | 名稱 | 分組 | 前置權限 |
|---|---|---|---|---|
| 0 | `request.read` | 車位需求讀 | 車位需求 | |
| 1 | `request.operate.self` | 車位需求操作（本人） | 車位需求 | `request.read` |
| 2 | `request.operate.dept` | 車位需求操作（同部門） | 車位需求 | `request.read` |
| 3 | `seat.query` | 查詢餘座 | 車位需求 | |
| 4 | `order.read` | 訂購單讀 | 訂購單 | |
| 5 | `order.operate.self` | 訂購單操作（本人） | 訂購單 | `order.read` |
| 6 | `order.operate.dept` | 訂購單操作（同部門） | 訂購單 | `order.read` |
| 7 | `ticket.export.self` | 車票匯出（本人） | 訂購單 | `order.read` |
| 8 | `ticket.export.dept` | 車票匯出（同部門） | 訂購單 | `order.read` |
| 9 | `product.read` | 產品審核讀 | 產品審核 | |
| 10 | `product.operate` | 產品審核操作 | 產品審核 | `product.read` |
| 11 | `report.read` | 銷售報表讀 | 銷售報表 | |
| 12 | `report.export` | 銷售報表匯出（CSV 與 Excel 報表都在銷售報表頁，合為一個，決定 2026-12-15） | 銷售報表 | `report.read` |

管理權限（`Role.adminPermissions`）：

| 位元 | 代碼 | 名稱 | 前置權限 |
|---|---|---|---|
| 0 | `admin.role.read` | 角色管理讀 | |
| 1 | `admin.role.operate` | 角色管理操作 | `admin.role.read` |
| 2 | `admin.user.read` | 使用者角色讀 | `admin.role.read`（指派角色要看得到角色，決定 2026-12-15） |
| 3 | `admin.user.operate` | 使用者角色操作 | `admin.user.read` |
| 4 | `admin.audit.read` | 異動紀錄讀 | |

代碼與名稱在寫規格時定稿，寫入 `ApiSpec/common/codes.md`，程式與規格由測試比對。

### 2.2 判斷規則

- 角色分四種（roleType）：網站角色（0，可有多個）、一般使用者（1，只有一個）、管理角色（10，可有多個）、超級管理者（100，只有一個）。程式以明確的值判斷種類，不以大小比較。一個角色只屬於一類權限：網站角色與一般使用者只有網站權限，管理角色只有管理權限。
- AppUser 中沒有這個員編（未登錄）：沒有權限使用此網站，網站權限與管理權限都是 0，不套用一般使用者。登入不會新增 AppUser，使用者要由管理頁（設定使用者）或初始資料腳本事先登錄。新版登入時未登錄回 403／S4031，不建立登入 cookie（第 6 節）；每次請求的權限檢查也照此判斷，涵蓋經舊版登入、還沒過期的 cookie。前端顯示說明頁。
- 有效的網站權限：使用者所有網站角色的 `sitePermissions` 以 OR 合併。
  - 在 AppUser 中、但沒有任何角色（網站角色與管理角色都沒有）：自動套用一般使用者的網站權限。
  - 有任何角色：只看指派的角色，不自動套用一般使用者（所以要讓某人完全沒有網站權限，指派一個什麼都不勾的網站角色即可）。一般使用者也可以被指派，指派後和其他網站角色一樣以 OR 合併。只有管理角色的人（純管理者）沒有網站權限；管理者也要用網站功能時，另外指派網站角色（可以是一般使用者）。
- 有效的管理權限：使用者所有管理角色的 `adminPermissions` 以 OR 合併；沒有管理角色就沒有管理權限。
- 超級管理者角色的兩欄權限值都是第 0～62 位全為 1（`0x7FFFFFFFFFFFFFFF`），所以照一般規則合併就擁有全部權限，之後新增的權限也包含在內，程式不必特別處理。
- 前置權限：檢查時同時要求該權限與前置權限的位元都是 1。只勾操作、沒勾讀的角色，該操作不生效。儲存角色時不另外驗證；管理頁勾選操作時自動勾讀，只是操作上的方便。
- 有本人／同部門範圍的操作，必須同時通過功能權限與資料範圍。新版一律以部門代號判斷（決定 2026-12-14）。舊版維持現狀，不在本功能處理。
  - 我的部門＝主要部門（AppUser 的 `deptId`，每次登入由新版 `SerpSingleSignOn` 從 `psppm01` 更新）＋額外部門（AppUserDept）。
  - 允許的條件（以車票匯出為例）：先看同部門，有 `ticket.export.dept`、且單據的部門在我的部門內，就允許，申請人是不是本人都一樣；不符合時，申請人是本人，看 `ticket.export.self`；其他一律不允許。另外都要有前置權限 `order.read`。只有 `.dept` 的人可以操作自己的單，條件是單據的部門在我的部門內。
  - 單據的部門用單據上記錄的申請人部門代號（`Request.applicantDeptId` 等，第 8 節）。部門代號空值不算同部門。
  - 建立需求單是個人的事，與部門無關，只看 `request.operate.self`。
  - 複製需求單是以一張既有的單為底建立新單：要有 `request.operate.self`（建立）；原單的申請人不是本人時，還要依上面的允許條件通過 `request.operate.dept`（原單是同部門其他人的）。複製在前端完成、送出的是建立需求單，後端只能檢查建立的權限，原單的範圍由前端判斷。
- 產品審核不分範圍。「只有本人的暫存可以編輯」是業務規則，由各支 API 自己檢查。
- 一般使用者角色在上線時勾選目前所有人都能做的事：所有讀、查詢餘座、三個「本人」與三個「同部門」操作（需求、訂購單、車票匯出）、產品審核操作，維持現行為。報表匯出目前只有設定檔白名單上的員編能用（見 1. 現況），一般使用者不勾，改由「報表匯出」角色處理（3.1）。

## 3. 資料表

AppUser、Role、AppUserRole 已建（`Centctrl.Api/Database/202612141100_create_AppUser_Role_AppUserRole.sql`）；AppUserDept 與初始資料也已建（見 3.1）。PermissionAuditLog 做管理用 API 時再建。

依 `docs/NEW_ARCHITECTURE.md` D14：腳本放 `Centctrl.Api/Database/`，以建立時間命名，可重複執行；主鍵用 BIGINT IDENTITY，純關聯表用複合主鍵；外鍵欄位建索引。時間存台灣時間，由程式傳入（D10）。純英數用 varchar，可能含中文用 nvarchar。

```sql
-- 使用者：登入時寫入；被指派角色但尚未登入的人只有員編
CREATE TABLE dbo.AppUser (
    id            BIGINT IDENTITY NOT NULL CONSTRAINT PK_AppUser PRIMARY KEY,
    userId        varchar(20)   NOT NULL CONSTRAINT UQ_AppUser_userId UNIQUE,  -- 員編
    userName      nvarchar(50)  NULL,
    userEmail     varchar(100)  NULL,
    unitId        nvarchar(10)  NULL,
    teamId        nvarchar(10)  NULL,      -- 主要組別，與 Request.applicantTeamId 同型別
    deptId        varchar(15)   NULL,      -- 部門代號，登入時從 psppm01.Pp01_dept 取得，與它同型別；查不到或空值時為 NULL
    lastLoginAt   datetime      NULL,      -- NULL 表示尚未登入
    accessVersion int           NOT NULL CONSTRAINT DF_AppUser_accessVersion DEFAULT 0,  -- 角色與額外部門異動時遞增，擋覆寫
    createdAt     datetime      NOT NULL
);

-- 角色：一列包含名稱與權限
CREATE TABLE dbo.Role (
    id          BIGINT IDENTITY NOT NULL CONSTRAINT PK_Role PRIMARY KEY,
    roleName    nvarchar(50)  NOT NULL CONSTRAINT UQ_Role_roleName UNIQUE,
    description nvarchar(200) NULL,
    roleType         tinyint NOT NULL,   -- 0 網站角色、1 一般使用者、10 管理角色、100 超級管理者；建立後不能更改
    sitePermissions  BIGINT  NOT NULL,   -- 網站權限位元值，第 0～62 位
    adminPermissions BIGINT  NOT NULL,   -- 管理權限位元值，第 0～62 位
    createdBy   varchar(20)   NOT NULL,
    createdAt   datetime      NOT NULL,
    modifiedBy  varchar(20)   NOT NULL,
    modifiedAt  datetime      NOT NULL,
    rowVer      rowversion    NOT NULL,   -- 儲存、刪除時擋覆寫
    CONSTRAINT CK_Role_roleType CHECK (roleType IN (0, 1, 10, 100)),
    -- 每種角色只能有對應那一類的權限；超級管理者兩欄都是第 0～62 位全為 1
    CONSTRAINT CK_Role_permissions CHECK (
        sitePermissions >= 0 AND adminPermissions >= 0
        AND (roleType IN (0, 1) AND adminPermissions = 0
          OR roleType = 10 AND sitePermissions = 0
          OR roleType = 100 AND sitePermissions = 9223372036854775807 AND adminPermissions = 9223372036854775807))
);
-- 一般使用者、超級管理者各只能一筆
CREATE UNIQUE INDEX UX_Role_roleType_system ON dbo.Role(roleType) WHERE roleType IN (1, 100);

-- 使用者有哪些角色
CREATE TABLE dbo.AppUserRole (
    appUserId BIGINT      NOT NULL CONSTRAINT FK_AppUserRole_AppUser REFERENCES dbo.AppUser(id),
    roleId    BIGINT      NOT NULL CONSTRAINT FK_AppUserRole_Role REFERENCES dbo.Role(id),  -- 不連帶刪除：有成員的角色不能刪
    createdBy varchar(20) NOT NULL,
    createdAt datetime    NOT NULL,
    CONSTRAINT PK_AppUserRole PRIMARY KEY (appUserId, roleId)
);
CREATE INDEX IX_AppUserRole_roleId ON dbo.AppUserRole(roleId);  -- 外鍵；查角色的成員

-- 使用者的額外部門
CREATE TABLE dbo.AppUserDept (
    appUserId BIGINT      NOT NULL CONSTRAINT FK_AppUserDept_AppUser REFERENCES dbo.AppUser(id),
    deptId    varchar(15) NOT NULL,   -- 與 AppUser.deptId、psppm01.Pp01_dept 同型別
    createdBy varchar(20) NOT NULL,
    createdAt datetime    NOT NULL,
    CONSTRAINT PK_AppUserDept PRIMARY KEY (appUserId, deptId)
);

-- 異動紀錄：只新增
CREATE TABLE dbo.PermissionAuditLog (
    id          BIGINT IDENTITY NOT NULL CONSTRAINT PK_PermissionAuditLog PRIMARY KEY,
    actorUserId varchar(20)   NOT NULL,
    action      tinyint       NOT NULL,   -- AuditAction 代碼（ApiSpec/common/codes.md）
    targetKey   nvarchar(50)  NOT NULL,   -- 角色名稱或員編
    beforeJson  nvarchar(max) NULL,       -- 權限以代碼與名稱記錄
    afterJson   nvarchar(max) NULL,
    traceId     varchar(64)   NOT NULL,
    createdAt   datetime      NOT NULL
);
CREATE INDEX IX_PermissionAuditLog_createdAt ON dbo.PermissionAuditLog(createdAt);  -- 異動紀錄查詢依時間區間
```

- 欄位長度（姓名、email、單位）在寫腳本前，以 SERP 回傳的實際長度與既有欄位核對後定稿。
- 刪除不刪列（2026-12-14 決定）：AppUser、Role 加 `dtime bigint NOT NULL DEFAULT 0`，0 表示沒刪除，刪除時寫入當下的 unix timestamp（秒）。員編、角色名稱與「一般使用者／超級管理者各一筆」的唯一性改為只限 `dtime = 0` 的篩選唯一索引。所有讀取只看 `dtime = 0`。刪除使用者時，AppUserRole、AppUserDept 的列直接刪除（刪除前的內容記在異動紀錄），避免已刪除的人仍算角色成員。實際 DDL 以 `Centctrl.Api/Database/202612141100_create_AppUser_Role_AppUserRole.sql` 為準。
- 異動紀錄查詢的篩選條件定案後，依實際條件調整索引。
- 權限功能完全不讀寫 `opagm20`（外部匯入、沒有人維護的表），使用者資料只來自登入（AppUser）。部門清單讀 `osm01`（`osm01_category = 'DEPT' AND osm01_culture = 'zh_tw'`），人員的部門代號在登入時讀 `psppm01`。兩張表程式都只讀不寫。

### 3.1 初始資料腳本

一支腳本建立，進 repo（`Centctrl.Api/Database/`），依 D14 交 DBA 執行；各環境內容相同，可重複執行。已完成：`Centctrl.Api/Database/202612141610_seed_roles_and_users.sql`。

1. 一般使用者角色（roleType 1），網站權限依 2.2 的上線預設。
2. 超級管理者角色（roleType 100），兩欄權限值都是 `9223372036854775807`（第 0～62 位全為 1）。
3. 只有員編的 AppUser（各環境相同：`260488`、`260251`），並在 AppUserRole 指派超級管理者。
4. 網站角色「報表匯出」（roleType 0），勾 `report.read` 與 `report.export`（前置權限一併勾，單獨指派也能匯出）。
5. 現行白名單 `ExportReportAuth:AllowedUserIds` 上的每個員編：建立只有員編的 AppUser，並指派一般使用者與「報表匯出」兩個角色。他們上線後能做的事與現在相同。員編清單取自 repo 的 `appsettings.json`（15 筆）；各環境是否另有覆寫，實作時確認。

超級管理者的增減只能由 DBA 執行 SQL。

## 4. 角色與管理規則

| 角色 | 出現在管理頁 | 誰能修改權限 | 誰能刪除 | 誰能指派 |
|---|---|---|---|---|
| 超級管理者（roleType 100） | 不出現 | 不能修改 | 不能刪除 | 只能由 DBA 執行 SQL |
| 管理角色（roleType 10） | 出現 | 超級管理者 | 超級管理者 | 超級管理者 |
| 一般使用者（roleType 1） | 出現 | 超級管理者、admin | 不能刪除 | 超級管理者、admin（沒有任何角色時也會自動套用） |
| 網站角色（roleType 0） | 出現 | 超級管理者、admin | 超級管理者、admin | 超級管理者、admin |

- admin＝擁有管理角色的人，能做的事由超級管理者建立管理角色時勾選的管理權限決定。管理角色可以有多個，例如只能看異動紀錄的、能管理網站角色的。
- 建立管理角色只有超級管理者能做；admin 不能建立、修改、刪除、指派管理角色，也不能移除別人身上的管理角色。
- 角色的種類在建立時選定，之後不能更改，要換種類就刪除重建。
- 額外部門只有擁有 `admin.user.operate` 的人（與超級管理者）能指派，每人最多 3 個，只能指派使用中（`Tb20_sts = 0`）的部門；已指派的部門之後停用，下次設定該使用者時就會移除（決定 2026-12-15）。
- 任何人都不能修改自己的角色指派與額外部門。修改自己擁有的角色內容不另外限制：admin 本來就有權管理網站角色。
- 角色還有成員時不能刪除，要先移除所有人的指派。由 AppUserRole 的外鍵保證（不連帶刪除），刪除時的外鍵錯誤轉成業務錯誤。
- 以上規則全部由後端 API 檢查；前端只是隱藏或停用。

## 5. 權限的取得與檢查

### 5.1 每次請求查 DB

- 不放進 cookie：權限異動立即生效。正式區有多台機器，不使用各機器的記憶體快取。
- 同一個請求只查一次，結果在請求內共用（scoped 服務）。
- 一次往返取回角色與部門：

```sql
SELECT u.id, r.roleType, r.sitePermissions, r.adminPermissions
FROM AppUser u
LEFT JOIN AppUserRole ur ON ur.appUserId = u.id
LEFT JOIN Role r      ON r.id = ur.roleId
WHERE u.userId = @userId;          -- DbType.AnsiString, size 20

SELECT u.deptId, d.deptId AS extraDeptId
FROM AppUser u
LEFT JOIN AppUserDept d ON d.appUserId = u.id
WHERE u.userId = @userId;
```

  第一段沒有資料：AppUser 中沒有這個員編，沒有任何權限（2.2）。有資料但角色欄位都是 NULL（沒有任何角色）：另取 `roleType = 1` 的網站權限。查詢走 `UQ_AppUser_userId` 與兩張關聯表的主鍵。
- 量過有負擔才改用 Redis 並在權限異動時清除。

### 5.2 新端點

- 在端點註冊時宣告需要的權限，例如 `.RequirePermission(Permission.OrderRead)`。由 `ApiPipeline` 在登入檢查之後檢查，不通過回 403「沒有權限」。
- 有本人／同部門範圍的操作，handler 查出單據後呼叫共用的範圍判斷（2.2），不通過丟 Forbidden 的 `ApiException`。
- 現有新端點 `RequestList`、`RequestDetail` 宣告 `request.read`。

### 5.3 舊端點

舊端點不做權限檢查，舊程式不修改，包含 `ExportReport`、`ExportDailyReportCsv` 的設定檔白名單（決定 2026-12-15）。

- 舊 API 改寫成新版時，才在新端點宣告權限（5.2），依 5.4 的對照表。
- 在那之前，呼叫舊版 API 的功能只靠前端隱藏與停用；直接呼叫 API 不受權限限制。
- 兩支報表匯出仍由白名單決定：白名單外的人即使在管理頁拿到報表匯出權限，匯出也會被舊程式擋下。初始資料的「報表匯出」角色指派給白名單上的員編（3.1），兩者一致；之後要增減能匯出的人，要同時改白名單，直到這兩支改寫新版。
- 舊端點的本人／同組範圍維持現況：取消需求單只比對主要組別，退票、換票、下載電子車票的後端沒有範圍檢查。這些在各自改寫新版時依 2.2 實作。

### 5.4 端點與權限對照

舊 API 改寫新版時，新端點要宣告的權限。依甲方規格 `FunctionList`。列出兩個權限時任一即可。

| 路徑 | 需要的權限 | 範圍檢查 |
|---|---|---|
| `/Request/QueryRequestList`、`/Request/QueryRequestDetails` | `request.read` | |
| `/Request/CreateRequest` | `request.operate.self` | |
| `/Request/CancelRequest` | `request.operate.self` 或 `.dept` | 新版實作 |
| `/Request/QueryBookingTimeAndBookedCount` | `request.operate.self`（只有建立需求單頁使用） | |
| `/Tickets/QueryRemainSeats` | `seat.query` | |
| `/Orders/QueryOrderList`、`/Orders/QueryOrderDetails`、`/Tickets/RefundTicketInfo` | `order.read` | |
| `/Tickets/CalculateChangeTicket`、`/Tickets/ConfirmChangeTicket`、`/Tickets/CalculateRefundTicket`、`/Tickets/ConfirmRefundTicket`、`/Tickets/UploadRefundDoc` | `order.operate.self` 或 `.dept` | 新版實作 |
| `/Tickets/GetETicket` | 後端維持現狀（`ExternalSystemCaller`，不需要登入 cookie，外部系統也呼叫），沒有登入者，不檢查；前端依 2.2 的範圍判斷顯示按鈕 | 新版（v2）要登入並做範圍檢查，前端改呼叫它；舊版其他單位也在用 |
| `/Product/QueryProductList`、`/Product/QueryProductDetails` | `product.read` | |
| `/Product/CreateProductProposal`、`/Product/DeleteProductProposalTemp`、`/Product/UploadProductImage`、`/Product/DeleteProductImage` | `product.operate` | |
| `/Report/` 下的各查詢（9 支） | `report.read` | |
| `/Report/ExportDailyReportCsv`、`/Report/ExportReport` | `report.export` | |
| `/Product/GetHolidayList` | 登入即可（建立需求單與查詢餘座頁使用） | |
| `/Common/GetFile` | 維持免登入（EDI 週報 CSV 也經由它下載），不檢查 | |
| `/Common/GetCodeList`、`/Common/GetTrainStationList` | 登入即可（進站時載入） | |
| `/Common/SerpSingleSignOn` | 免登入；改寫為新版（第 6 節） | |
| `/api/v2/...` 的新版 | 與對應的舊版路徑相同 | |

GetETicket、GetFile 改寫新版時的處理記在 `docs/STRANGLER_PLAN.md` 第 8 節 Q13。

新端點宣告的權限與規格「權限」欄一致，由架構測試檢查。

## 6. 管理用 API

已完成（2026-12-14）。規格：`ApiSpec/Permission/PermissionMine.md`、`PermissionDefinitions.md`，`ApiSpec/Role/RoleList.md`、`RoleSave.md`、`RoleDelete.md`，`ApiSpec/User/UserList.md`、`UserSave.md`、`UserDelete.md`，`ApiSpec/Dept/DeptList.md`，`ApiSpec/Audit/AuditList.md`；業務錯誤碼 B9001～B9011 寫在各規格。下表是規劃時的內容，實際以規格為準；比規劃多了刪除使用者（UserDelete，dtime 記刪除時間）。角色對外以 `roleKey`（隨機 8 碼）識別，不輸出 id。部門清單列出所有部門並標示是否使用中（`Tb20_sts = 0`）；部門名稱由前端以部門清單對照，使用者列表只回傳部門代號（決定 2026-12-15）。

路徑在 `/api/v2/` 下，屬於前端網頁用的端點（只檢查登入 cookie，NEW_ARCHITECTURE D8）。每支都要有 `ApiSpec/<群組>/<API>.md`，並加進 `ApiSpec/API_LIST.md`。

| API | 權限 | 內容 |
|---|---|---|
| 取得我的權限 | 登入即可 | 只讀不寫；回傳權限代碼清單、我的部門（主要與額外）、是否為超級管理者 |
| 權限定義 | `admin.role.read` | 兩類權限各自的代碼、名稱、分組、前置權限、排序 |
| 角色列表 | `admin.role.read` | 不含超級管理者；含 roleType、該類的權限代碼、成員數、rowVer |
| 儲存角色 | `admin.role.operate` | 新增（選定種類）或修改；依第 4 節檢查；以 rowVer 做條件式更新 |
| 刪除角色 | `admin.role.operate` | 不能刪除一般使用者；以 rowVer 做條件式刪除 |
| 使用者列表 | `admin.user.read` | AppUser 與其角色、額外部門；可依員編、姓名、部門、角色篩選並分頁。擁有超級管理者角色的人照常列出，角色欄包含超級管理者角色；設定 API 拒絕修改這些人的角色與額外部門（超級管理者不能透過管理頁操作） |
| 部門清單 | 登入即可（2026-12-23 由 `admin.user.read` 改） | `osm01` 的部門代號與名稱（`osm01_category = 'DEPT' AND osm01_culture = 'zh_tw'`），依排列順序排序，供指派額外部門時選擇，以及前端對照部門名稱 |
| 設定使用者的角色與額外部門 | `admin.user.operate` | 依第 4 節檢查；員編尚無 AppUser 時新增一筆只有員編的資料（不驗證員編是否存在，打錯的員編只會留下一筆從未登入的資料）；以 `accessVersion` 做條件式更新 |
| 異動紀錄查詢 | `admin.audit.read` | 依時間區間、操作者、對象篩選並分頁 |

登入（已完成 2026-12-14，`/api/v2/auth/login`，規格 `ApiSpec/Auth/Login.md`）：在 `Centctrl.Api` 寫新版 `/Common/SerpSingleSignOn` 取代舊版。流程：SERP 驗證成功 → 以員編查 `psppm01.Pp01_dept` 取得部門代號（查不到或空值時為 NULL；空值依 2.2 不算同部門） → 更新 AppUser 中這個員編的姓名、email、單位、組別、部門代號與 `lastLoginAt`（只更新不新增；AppUser 中沒有這個員編時回 403／S4031「沒有使用此網站的權限」，不建立 cookie） → 建立登入 cookie（claims 加上部門代號）。更新 AppUser 失敗視同登入失敗：不建立 cookie，回 500。更新放在建立 cookie 之前，是為了失敗時不留下有效的登入。

寫入規則：

- 儲存角色：同一個交易內 `UPDATE Role ... WHERE id = @id AND rowVer = @rowVer`，影響 0 筆回「資料已被他人修改」；角色名稱重複由唯一約束擋下，轉成業務錯誤（D7）。
- 設定使用者：同一個交易內 `UPDATE AppUser SET accessVersion = accessVersion + 1 WHERE id = @id AND accessVersion = @expected`，影響 0 筆回衝突；成功後重寫該使用者的 AppUserRole 與 AppUserDept。新增只有員編的 AppUser 時，同時送達的兩個請求由唯一約束擋下其一，被擋下的回「員編已登錄過」（B9011）；不帶版本登錄已登錄的員編也回 B9011。
- 每次異動在同一個交易內寫入 PermissionAuditLog。

## 7. 實作順序

1. 規格：權限代碼與 roleType 寫入 `ApiSpec/common/codes.md`；寫第 6 節各 API 的規格。
2. 資料表與初始資料腳本（第 3 節），本機以 `./db/apply-patches.sh` 套用。已完成，只剩 PermissionAuditLog（做管理用 API 時建）。初始資料腳本是 `Centctrl.Api/Database/202612141610_seed_roles_and_users.sql`。
3. 權限核心：權限 enum 與定義、每次請求的權限讀取、範圍判斷、新端點的 `RequirePermission`（已完成）。新端點未登錄回 403／S4031。
4. 舊端點的全域檢查：不做（5.3，決定 2026-12-15）。
5. 管理用 API（已完成）。
6. 測試：
   - 單元測試：位元位置、有效權限的合併（AppUser 不存在、無角色、多角色、超級管理者）、前置權限、範圍判斷的每個分支、第 4 節的每條管理規則。
   - 黑箱測試：每支管理 API 的正常流程、輸入錯誤、未登入、無權限、並發寫入；新端點在有權限、無權限時的回應。
   - 架構測試：需要登入的新端點都宣告權限且與規格一致；程式的權限定義與 `common/permissions.md` 一致。
7. 更新 `docs/NEW_ARCHITECTURE.md` D8「角色授權」一句為現行做法（使用者已同意，只改這一句）。
8. 用 `./test-local.sh` 跑全部測試。

分支從 `feature/20261203_新架構_QueryRequestList` 切出 `feature/20261207_權限管理`（權限功能建立在該分支的 `Centctrl.Api` 之上，`testing` 還沒有這些程式）。

## 8. 單據的部門代號

新版以部門代號判斷資料範圍（2.2），單據上要有申請人的部門代號（決定 2026-12-14）：

- 有記錄組別的表都加部門代號欄：`Request.applicantDeptId`（對應 `applicantTeamId`）、`TrhProduct.appliedDeptId`（對應 `appliedTeamId`），varchar(15) 可為 NULL。訂購單、車票經由需求單取得。腳本 `Centctrl.Api/Database/202612141500_add_deptId_Request_TrhProduct.sql`。
- 既有資料以申請人員編對 `psppm01` 補上部門代號。補的是申請人現在的部門，不是建單當時的部門；`psppm01` 查不到或部門空值的維持 NULL（不算同部門）。
- 新版建立單據時記錄申請人當時的部門代號；申請人之後換部門，單據的部門不變（決定 2026-12-14）。

舊版建立需求單、產品提案（含對外系統的 `InApi/CreateTktOrder`）在改寫新版之前不會寫部門代號，這段期間新建的單維持 NULL，不另外補值（決定 2026-12-14）；依 2.2 只有申請人本人能操作。

## 9. 待確認

| # | 項目 | 說明 |
|---|---|---|
| 1 | 舊程式退票、換票、下載電子車票的後端沒有本人／同組檢查；GetETicket 不需要登入（只要求 Basic 與 IP／員編白名單）、GetFile 免驗證 | 是否列入給團隊的回報，實作時決定 |
| 2 | 前端改接新版登入前要先登錄的使用者名單 | 未登錄的人不能登入（2.2）。現有使用者的名單從哪裡來，上線前決定 |

## 10. 前端（後端與管理功能完成後處理）

前端的實作依據見 [PERMISSION_FRONTEND_PLAN.md](PERMISSION_FRONTEND_PLAN.md)。

- 導覽與路由依權限顯示；按鈕依權限與範圍判斷。
- 管理頁的版面與文案由我方決定。
- 前端判斷按鈕一律以部門代號判斷（2.2），呼叫舊版 API 的按鈕也一樣；舊版後端不做範圍檢查（5.3）。
- 範圍判斷（2.2）做成一個共用函式，取代現有的 `canOperate`；需求取消、複製、換票、退票、車票匯出都用它。
