/* Centctrl.Api 初次套用：server_repo/Centctrl.Api/Database/ 的全部腳本，依檔名順序合併成一支。
   - 每段都可重複執行（先檢查物件是否存在），重跑或中途失敗後再跑都不會出錯。
   - 請在 CENTCTRLAPI 的資料庫上執行（本檔不寫 USE，請先選好資料庫）。
   - 檔案為 UTF-8（含 BOM），角色名稱等中文字串以 N'...' 寫入。
   - 各段腳本與內容的 SHA-256：
       202612041700_add_index_Request_list.sql  7aff2e0964c949e78a6e20f80f0311f1f6a1d47734fc280d4ebfa311337cbe3d
       202612141100_create_AppUser_Role_AppUserRole.sql  a7c60b9f645fd31b52f8d62ad19ccea626ef891c85fb73808a5560c041b73f49
       202612141500_add_deptId_Request_TrhProduct.sql  3e6f363ca73c4bb3153c795c161bd886ec20381a7c6746e29627f8943f6d1ff7
       202612141600_create_AppUserDept.sql  b109de9dab00e4790f96694eebee2a22372383e78f03414266cc696eed55cf04
       202612141610_seed_roles_and_users.sql  00a965877dcfb8c94611df91b058b8dac85d4bacdd92412fda011b096fafdfa4
       202612141700_create_PermissionAuditLog.sql  5f63d00cdadf14ee4c077f3688d5668c89568b298a959330a0e19580d22e0348
       202612161500_add_index_Ticket_bookOrdrNo.sql  bf9a49e21099fe064af293d19d148b09c394504babd4dbcf87f4665cd16af56f
       202612161800_alter_ApiCallLog_for_TrhClient.sql  2b8f2cdf6061e9b558d2272be5784210e6f70b21aeb0b2eebb97e1d94404e6a7
       202612181030_add_cancelledAt_RequestLeg.sql  5b085772395f8f86db1e1984fa9e4aabb28da036ac31526565a209627b597066
*/
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
SET NOCOUNT ON;
GO

-- ======================================================================
-- 202612041700_add_index_Request_list.sql
-- ======================================================================
PRINT N'▶ 202612041700_add_index_Request_list.sql';
GO
/* QueryRequestList 用的索引。可重複執行。
   - IX_Request_createdAt：列表排序（建立時間新到舊、需求單號大到小），不帶篩選時依序讀取前幾筆即可。
   - IX_Request_applicantNo_createdAt：依申請人員編篩選（含「只看我的」）。
   - IX_RequestLeg_boardingDate：依去程乘車日篩選。 */
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.Request') AND name = N'IX_Request_createdAt')
    CREATE INDEX IX_Request_createdAt ON dbo.Request (createdAt DESC, reqOrdrNo DESC);

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.Request') AND name = N'IX_Request_applicantNo_createdAt')
    CREATE INDEX IX_Request_applicantNo_createdAt ON dbo.Request (applicantNo, createdAt DESC, reqOrdrNo DESC);

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.RequestLeg') AND name = N'IX_RequestLeg_boardingDate')
    CREATE INDEX IX_RequestLeg_boardingDate ON dbo.RequestLeg (boardingDate, direction) INCLUDE (reqOrdrNo);
GO

-- ======================================================================
-- 202612141100_create_AppUser_Role_AppUserRole.sql
-- ======================================================================
PRINT N'▶ 202612141100_create_AppUser_Role_AppUserRole.sql';
GO
/* 權限管理：使用者、角色、使用者的角色。可重複執行。
   - AppUser：由權限管理事先登錄（只有員編），登入時（新版 auth/login）更新姓名、部門等資料。AppUser 中沒有的員編沒有使用此網站的權限。
   - Role：角色與權限位元。roleType 0 網站角色、1 一般使用者、10 管理角色、100 超級管理者。
   - AppUserRole：使用者有哪些角色。
   - IX_AppUserRole_roleId：外鍵；查角色的成員、刪除角色前檢查有沒有成員。
   - 刪除不刪列：AppUser、Role 的 dtime 為 0 表示沒刪除，刪除時寫入當下的 unix timestamp（秒）。
     唯一性只限沒刪除的列（篩選的唯一索引），刪除後可再建立同員編、同名稱的資料。 */
IF OBJECT_ID(N'dbo.AppUser', N'U') IS NULL
    CREATE TABLE dbo.AppUser (
        id            BIGINT IDENTITY NOT NULL CONSTRAINT PK_AppUser PRIMARY KEY,
        userId        varchar(20)   NOT NULL,  -- 員編，與 psppm01.pp01_stfn 同型別
        userName      nvarchar(50)  NULL,      -- SERP 回的姓名
        userEmail     varchar(100)  NULL,      -- SERP 回的 email
        unitId        nvarchar(10)  NULL,      -- SERP 回的單位
        teamId        nvarchar(10)  NULL,      -- SERP 回的組別，與 Request.applicantTeamId 同型別
        deptId        varchar(15)   NULL,      -- 部門代號，登入時取自 psppm01.Pp01_dept；查不到或空值為 NULL
        lastLoginAt   datetime      NULL,      -- NULL 表示還沒登入過
        accessVersion int           NOT NULL CONSTRAINT DF_AppUser_accessVersion DEFAULT 0,  -- 角色與額外部門異動時遞增，擋覆寫
        createdAt     datetime      NOT NULL,
        dtime         bigint        NOT NULL CONSTRAINT DF_AppUser_dtime DEFAULT 0  -- 0 沒刪除；刪除時的 unix timestamp
    );

-- 員編在沒刪除的使用者中唯一；登入、每次請求讀權限都以員編查
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.AppUser') AND name = N'UX_AppUser_userId')
    CREATE UNIQUE INDEX UX_AppUser_userId ON dbo.AppUser (userId) WHERE dtime = 0;

IF OBJECT_ID(N'dbo.Role', N'U') IS NULL
    CREATE TABLE dbo.Role (
        id               BIGINT IDENTITY NOT NULL CONSTRAINT PK_Role PRIMARY KEY,
        roleKey          char(8)       NOT NULL
            CONSTRAINT DF_Role_roleKey DEFAULT LEFT(REPLACE(CONVERT(char(36), NEWID()), '-', ''), 8),  -- 對外識別角色（API 不輸出 id）：隨機 8 碼 16 進位
        roleName         nvarchar(50)  NOT NULL,
        description      nvarchar(200) NULL,
        roleType         tinyint       NOT NULL,  -- 建立後不能更改
        sitePermissions  BIGINT        NOT NULL,  -- 網站權限位元值，第 0～62 位
        adminPermissions BIGINT        NOT NULL,  -- 管理權限位元值，第 0～62 位
        createdBy        varchar(20)   NOT NULL,
        createdAt        datetime      NOT NULL,
        modifiedBy       varchar(20)   NOT NULL,
        modifiedAt       datetime      NOT NULL,
        rowVer           rowversion    NOT NULL,  -- 儲存、刪除時擋覆寫
        dtime            bigint        NOT NULL CONSTRAINT DF_Role_dtime DEFAULT 0,  -- 0 沒刪除；刪除時的 unix timestamp
        CONSTRAINT CK_Role_roleType CHECK (roleType IN (0, 1, 10, 100)),
        -- 每種角色只能有對應那一類的權限；超級管理者兩欄都是第 0～62 位全為 1
        CONSTRAINT CK_Role_permissions CHECK (
            sitePermissions >= 0 AND adminPermissions >= 0
            AND (roleType IN (0, 1) AND adminPermissions = 0
              OR roleType = 10 AND sitePermissions = 0
              OR roleType = 100 AND sitePermissions = 9223372036854775807 AND adminPermissions = 9223372036854775807))
    );

-- API 以 roleKey 指定角色
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.Role') AND name = N'UX_Role_roleKey')
    CREATE UNIQUE INDEX UX_Role_roleKey ON dbo.Role (roleKey);

-- 角色名稱在沒刪除的角色中唯一
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.Role') AND name = N'UX_Role_roleName')
    CREATE UNIQUE INDEX UX_Role_roleName ON dbo.Role (roleName) WHERE dtime = 0;

-- 一般使用者、超級管理者各只能一筆（沒刪除的）
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.Role') AND name = N'UX_Role_roleType_system')
    CREATE UNIQUE INDEX UX_Role_roleType_system ON dbo.Role (roleType) WHERE roleType IN (1, 100) AND dtime = 0;

IF OBJECT_ID(N'dbo.AppUserRole', N'U') IS NULL
    CREATE TABLE dbo.AppUserRole (
        appUserId BIGINT      NOT NULL CONSTRAINT FK_AppUserRole_AppUser REFERENCES dbo.AppUser (id),
        roleId    BIGINT      NOT NULL CONSTRAINT FK_AppUserRole_Role REFERENCES dbo.Role (id),  -- 不連帶刪除：還有成員的角色不能刪
        createdBy varchar(20) NOT NULL,
        createdAt datetime    NOT NULL,
        CONSTRAINT PK_AppUserRole PRIMARY KEY (appUserId, roleId)
    );

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.AppUserRole') AND name = N'IX_AppUserRole_roleId')
    CREATE INDEX IX_AppUserRole_roleId ON dbo.AppUserRole (roleId);
GO

-- ======================================================================
-- 202612141500_add_deptId_Request_TrhProduct.sql
-- ======================================================================
PRINT N'▶ 202612141500_add_deptId_Request_TrhProduct.sql';
GO
/* 單據記錄申請人的部門代號（權限管理以部門判斷資料範圍）。可重複執行。
   - Request.applicantDeptId、TrhProduct.appliedDeptId：與既有的 applicantTeamId／appliedTeamId 對應，型別與 psppm01.Pp01_dept 相同。
   - 補值：以申請人員編對 psppm01 取部門代號，只補還沒有值的列。psppm01 是目前的人員資料，補上的是申請人現在的部門，不是建單當時的部門。
     psppm01 查不到或部門是空值的維持 NULL。 */
IF COL_LENGTH(N'dbo.Request', N'applicantDeptId') IS NULL
    ALTER TABLE dbo.Request ADD applicantDeptId varchar(15) NULL;

IF COL_LENGTH(N'dbo.TrhProduct', N'appliedDeptId') IS NULL
    ALTER TABLE dbo.TrhProduct ADD appliedDeptId varchar(15) NULL;
GO

-- applicantNo 是 nvarchar(10)／varchar(10)，pp01_stfn 是 varchar(20)：轉成 varchar 再比對，用得到 psppm01 的主鍵
UPDATE r
SET applicantDeptId = NULLIF(LTRIM(RTRIM(p.Pp01_dept)), '')
FROM dbo.Request r
JOIN dbo.psppm01 p ON p.pp01_stfn = CAST(r.applicantNo AS varchar(20))
WHERE r.applicantDeptId IS NULL;

UPDATE x
SET appliedDeptId = NULLIF(LTRIM(RTRIM(p.Pp01_dept)), '')
FROM dbo.TrhProduct x
JOIN dbo.psppm01 p ON p.pp01_stfn = CAST(x.applicantNo AS varchar(20))
WHERE x.appliedDeptId IS NULL;
GO

-- ======================================================================
-- 202612141600_create_AppUserDept.sql
-- ======================================================================
PRINT N'▶ 202612141600_create_AppUserDept.sql';
GO
/* 權限管理：使用者的額外部門（主要部門在 AppUser.deptId）。可重複執行。
   主鍵 (appUserId, deptId)：每次請求依使用者讀取全部額外部門。 */
IF OBJECT_ID(N'dbo.AppUserDept', N'U') IS NULL
    CREATE TABLE dbo.AppUserDept (
        appUserId BIGINT      NOT NULL CONSTRAINT FK_AppUserDept_AppUser REFERENCES dbo.AppUser (id),
        deptId    varchar(15) NOT NULL,  -- 與 AppUser.deptId、psppm01.Pp01_dept 同型別
        createdBy varchar(20) NOT NULL,
        createdAt datetime    NOT NULL,
        CONSTRAINT PK_AppUserDept PRIMARY KEY (appUserId, deptId)
    );
GO

-- ======================================================================
-- 202612141610_seed_roles_and_users.sql
-- ======================================================================
PRINT N'▶ 202612141610_seed_roles_and_users.sql';
GO
/* 權限管理的初始資料，各環境相同。可重複執行：已存在的角色與使用者不覆寫。
   - 一般使用者（roleType 1）：沒有任何角色的已登錄使用者自動套用。網站權限：所有讀、查詢餘座、三個本人與三個同部門操作、產品審核操作
     （位元 0～11 = 4095；不含報表匯出）。
   - 超級管理者（roleType 100）：兩欄權限第 0～62 位全為 1。成員：260488、260251；增減只能由 DBA 執行 SQL。
   - 系統管理（roleType 10）：管理權限全部勾選（位元 0～4 = 31），沒有網站權限。成員：ZZZ437、ZZZ393、260675。
   - 報表匯出（roleType 0）：report.read 與 report.export（位元 11、12 = 6144），單獨指派也能匯出。
     成員：原設定檔 ExportReportAuth:AllowedUserIds 的員編與 260675，同時指派一般使用者，能做的事與原本相同。 */
DECLARE @now datetime = GETDATE();

-- 超級管理者先建立（id 最小）
IF NOT EXISTS (SELECT 1 FROM dbo.Role WHERE roleType = 100 AND dtime = 0)
    INSERT INTO dbo.Role (roleName, description, roleType, sitePermissions, adminPermissions, createdBy, createdAt, modifiedBy, modifiedAt)
    VALUES (N'超級管理者', N'擁有全部權限；只能由 DBA 以 SQL 增減成員', 100, 9223372036854775807, 9223372036854775807, 'system', @now, 'system', @now);

IF NOT EXISTS (SELECT 1 FROM dbo.Role WHERE roleType = 1 AND dtime = 0)
    INSERT INTO dbo.Role (roleName, description, roleType, sitePermissions, adminPermissions, createdBy, createdAt, modifiedBy, modifiedAt)
    VALUES (N'一般使用者', N'沒有任何角色的已登錄使用者自動套用', 1, 4095, 0, 'system', @now, 'system', @now);

IF NOT EXISTS (SELECT 1 FROM dbo.Role WHERE roleName = N'系統管理' AND dtime = 0)
    INSERT INTO dbo.Role (roleName, description, roleType, sitePermissions, adminPermissions, createdBy, createdAt, modifiedBy, modifiedAt)
    VALUES (N'系統管理', N'所有管理權限', 10, 0, 31, 'system', @now, 'system', @now);

IF NOT EXISTS (SELECT 1 FROM dbo.Role WHERE roleName = N'報表匯出' AND dtime = 0)
    INSERT INTO dbo.Role (roleName, description, roleType, sitePermissions, adminPermissions, createdBy, createdAt, modifiedBy, modifiedAt)
    VALUES (N'報表匯出', N'銷售報表匯出', 0, 6144, 0, 'system', @now, 'system', @now);

DECLARE @users TABLE (userId varchar(20) NOT NULL, roleName nvarchar(50) NOT NULL);
INSERT INTO @users (userId, roleName) VALUES
    ('260488', N'超級管理者'), ('260251', N'超級管理者'),
    ('007257', N'一般使用者'), ('190783', N'一般使用者'), ('180219', N'一般使用者'), ('230260', N'一般使用者'),
    ('220537', N'一般使用者'), ('240578', N'一般使用者'), ('250573', N'一般使用者'), ('00D899', N'一般使用者'),
    ('260230', N'一般使用者'), ('260251', N'一般使用者'), ('007499', N'一般使用者'), ('220134', N'一般使用者'),
    ('250509', N'一般使用者'), ('ZZZ437', N'一般使用者'), ('ZZZ393', N'一般使用者'), ('260675', N'一般使用者'),
    ('007257', N'報表匯出'), ('190783', N'報表匯出'), ('180219', N'報表匯出'), ('230260', N'報表匯出'),
    ('220537', N'報表匯出'), ('240578', N'報表匯出'), ('250573', N'報表匯出'), ('00D899', N'報表匯出'),
    ('260230', N'報表匯出'), ('260251', N'報表匯出'), ('007499', N'報表匯出'), ('220134', N'報表匯出'),
    ('250509', N'報表匯出'), ('ZZZ437', N'報表匯出'), ('ZZZ393', N'報表匯出'), ('260675', N'報表匯出'),
    ('ZZZ437', N'系統管理'), ('ZZZ393', N'系統管理'), ('260675', N'系統管理');

-- 只有員編的使用者（還沒登入過），登入時由 SerpSingleSignOn 補上姓名等資料
INSERT INTO dbo.AppUser (userId, createdAt)
SELECT DISTINCT x.userId, @now
FROM @users x
WHERE NOT EXISTS (SELECT 1 FROM dbo.AppUser u WHERE u.userId = x.userId AND u.dtime = 0);

INSERT INTO dbo.AppUserRole (appUserId, roleId, createdBy, createdAt)
SELECT u.id, r.id, 'system', @now
FROM @users x
JOIN dbo.AppUser u ON u.userId = x.userId AND u.dtime = 0
JOIN dbo.Role r ON r.roleName = x.roleName AND r.dtime = 0
WHERE NOT EXISTS (SELECT 1 FROM dbo.AppUserRole ur WHERE ur.appUserId = u.id AND ur.roleId = r.id);
GO

-- ======================================================================
-- 202612141700_create_PermissionAuditLog.sql
-- ======================================================================
PRINT N'▶ 202612141700_create_PermissionAuditLog.sql';
GO
/* 權限管理：角色與使用者設定的異動紀錄。可重複執行。
   - 每次新增／修改／刪除角色、設定／刪除使用者，在同一個交易內寫一筆。
   - action：AuditAction 代碼（ApiSpec/common/codes.md）。
   - targetKey：角色名稱或員編。beforeJson／afterJson：異動前後的內容，權限以代碼記錄；新增時 before 為 NULL，刪除時 after 為 NULL。
   - IX_PermissionAuditLog_createdAt：異動紀錄查詢一定帶日期區間，依時間排序。 */
IF OBJECT_ID(N'dbo.PermissionAuditLog', N'U') IS NULL
    CREATE TABLE dbo.PermissionAuditLog (
        id          BIGINT IDENTITY NOT NULL CONSTRAINT PK_PermissionAuditLog PRIMARY KEY,
        actorUserId varchar(20)   NOT NULL,
        action      tinyint       NOT NULL,
        targetKey   nvarchar(50)  NOT NULL,
        beforeJson  nvarchar(max) NULL,
        afterJson   nvarchar(max) NULL,
        traceId     varchar(64)   NOT NULL,
        createdAt   datetime      NOT NULL
    );

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.PermissionAuditLog') AND name = N'IX_PermissionAuditLog_createdAt')
    CREATE INDEX IX_PermissionAuditLog_createdAt ON dbo.PermissionAuditLog (createdAt);
GO

-- ======================================================================
-- 202612161500_add_index_Ticket_bookOrdrNo.sql
-- ======================================================================
PRINT N'▶ 202612161500_add_index_Ticket_bookOrdrNo.sql';
GO
/* 依訂購單號找車票用的索引。可重複執行。
   - IX_Ticket_bookOrdrNo_direction：OrderList 的「有列出的車票」條件（座位狀態不是 24）與當頁的車次、
     OrderDetail 讀需求單的車票。
     既有的 UX_Ticket_passenger 也以 bookOrdrNo, direction 開頭，但它是篩選索引（排除座位狀態 6、7、8、23、24），
     查詢要包含這些狀態的車票時用不到，所以另建不篩選的索引。 */
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.Ticket') AND name = N'IX_Ticket_bookOrdrNo_direction')
    CREATE INDEX IX_Ticket_bookOrdrNo_direction ON dbo.Ticket (bookOrdrNo, direction) INCLUDE (tktSeatStatus);
GO

-- ======================================================================
-- 202612161800_alter_ApiCallLog_for_TrhClient.sql
-- ======================================================================
PRINT N'▶ 202612161800_alter_ApiCallLog_for_TrhClient.sql';
GO
/* 新程式的台鐵 client（Shared/Trh/TrhClient）寫 ApiCallLog 用的欄位。可重複執行。
   新程式送出前先寫一筆、有結果時更新，每次實際送出（含重試）各一筆（docs：NEW_ARCHITECTURE D9「呼叫紀錄」）。
   只新增可 null 的欄位、把 responseAt 改為可 null；舊程式照舊在呼叫結束後寫一筆，寫入不受影響。
   - status：0 已記錄、1 已送出、2 成功、3 台鐵業務錯誤、4 結果不明、5 已查證；舊程式寫的為 null
   - sentAt：限流放行、實際送出的時間；requestAt 為寫入紀錄的時間，相減為排隊時間
   - attemptNo：第幾次送出，從 1 起算；同一個呼叫的各筆共用同一個 extTransactionNo */
IF COL_LENGTH(N'dbo.ApiCallLog', N'status') IS NULL
    ALTER TABLE dbo.ApiCallLog ADD status tinyint NULL;
IF COL_LENGTH(N'dbo.ApiCallLog', N'sentAt') IS NULL
    ALTER TABLE dbo.ApiCallLog ADD sentAt datetime2(3) NULL;
IF COL_LENGTH(N'dbo.ApiCallLog', N'attemptNo') IS NULL
    ALTER TABLE dbo.ApiCallLog ADD attemptNo int NULL;
IF COL_LENGTH(N'dbo.ApiCallLog', N'extTransactionNo') IS NULL
    ALTER TABLE dbo.ApiCallLog ADD extTransactionNo varchar(36) NULL;
IF COL_LENGTH(N'dbo.ApiCallLog', N'extOrderNo') IS NULL
    ALTER TABLE dbo.ApiCallLog ADD extOrderNo varchar(36) NULL;
IF COL_LENGTH(N'dbo.ApiCallLog', N'refType') IS NULL
    ALTER TABLE dbo.ApiCallLog ADD refType varchar(20) NULL;
IF COL_LENGTH(N'dbo.ApiCallLog', N'refNo') IS NULL
    ALTER TABLE dbo.ApiCallLog ADD refNo varchar(30) NULL;
GO

IF EXISTS (SELECT 1 FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.ApiCallLog') AND name = N'responseAt' AND is_nullable = 0)
    ALTER TABLE dbo.ApiCallLog ALTER COLUMN responseAt datetime NULL;
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.ApiCallLog') AND name = N'IX_ApiCallLog_extTransactionNo')
    CREATE INDEX IX_ApiCallLog_extTransactionNo ON dbo.ApiCallLog (extTransactionNo) WHERE extTransactionNo IS NOT NULL;
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.ApiCallLog') AND name = N'IX_ApiCallLog_extOrderNo')
    CREATE INDEX IX_ApiCallLog_extOrderNo ON dbo.ApiCallLog (extOrderNo) WHERE extOrderNo IS NOT NULL;
-- 對帳掃描：已送出（1）、結果不明（4）的紀錄
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.ApiCallLog') AND name = N'IX_ApiCallLog_status_pending')
    CREATE INDEX IX_ApiCallLog_status_pending ON dbo.ApiCallLog (status, requestAt) WHERE status IN (1, 4);
GO

-- ======================================================================
-- 202612181030_add_cancelledAt_RequestLeg.sql
-- ======================================================================
PRINT N'▶ 202612181030_add_cancelledAt_RequestLeg.sql';
GO
/* 需求單方向記錄取消時間（RequestCancel 寫入）。可重複執行。
   - 有值表示該方向被取消、不再購票；方向狀態以此判斷為已取消。
   - 可為 NULL，舊程式的寫入不受影響。既有資料不補值：沒有值時方向狀態照原規則（完成時間與預計購票時間）判斷。 */
IF COL_LENGTH(N'dbo.RequestLeg', N'cancelledAt') IS NULL
    ALTER TABLE dbo.RequestLeg ADD cancelledAt datetime NULL;
GO

PRINT N'✓ 全部完成';
GO
