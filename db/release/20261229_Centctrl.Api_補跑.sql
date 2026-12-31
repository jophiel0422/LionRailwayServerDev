/* Centctrl.Api 補跑：server_repo/Centctrl.Api/Database/ 中 202612181030_add_cancelledAt_RequestLeg.sql 之後的腳本，依檔名順序合併成一支。
   - 每段都可重複執行（先檢查物件是否存在），重跑或中途失敗後再跑都不會出錯。
   - 請在 CENTCTRLAPI 的資料庫上執行（本檔不寫 USE，請先選好資料庫）。
   - 檔案為 UTF-8（含 BOM），角色名稱等中文字串以 N'...' 寫入。
   - 各段腳本與內容的 SHA-256：
       202612211207_create_IdempotencyKey.sql  f900b25cd25d051c298da779438aacd88902ae5b17c1e64934e0dc6518e80637
       202612221030_create_osm01.sql  ed0261112a05ccb9fc55c9f1836c1c3e79abf771678c41f747566490dad1d771
       202612231100_add_index_ReportDetail_date.sql  19b4db1fcf31f6415cff5e352e7fd1789a9ee8f7fd98c3b0d46873502bc2d631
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
-- 202612211207_create_IdempotencyKey.sql
-- ======================================================================
PRINT N'▶ 202612211207_create_IdempotencyKey.sql';
GO
/* 重複送出防護的紀錄（ApiSpec/common/envelope.md「重複送出防護」）。可重複執行。
   - 有重複送出防護的 API 成功時，在同一個交易內寫一筆；送出失敗不寫。
   - 同一位登入者、同一支 API、同一個識別碼只有一筆（UX_IdempotencyKey）。查詢依這三欄，識別碼放第一欄。
   - endpoint：API 路徑（小寫），例如 /api/v2/request/create。requestHash：請求內容（欄位依名稱排序後）的 SHA-256。
   - responseJson：成功回應的 data，重送時原樣回傳。
   - 保留 48 小時。IX_IdempotencyKey_createdAt：建立紀錄的請求在交易提交後，依 createdAt 分批刪除過期紀錄。 */
IF OBJECT_ID(N'dbo.IdempotencyKey', N'U') IS NULL
    CREATE TABLE dbo.IdempotencyKey (
        id             BIGINT IDENTITY NOT NULL CONSTRAINT PK_IdempotencyKey PRIMARY KEY,
        idempotencyKey uniqueidentifier NOT NULL,
        userId         varchar(20)      NOT NULL,
        endpoint       varchar(100)     NOT NULL,
        requestHash    binary(32)       NOT NULL,
        responseJson   nvarchar(max)    NOT NULL,
        createdAt      datetime         NOT NULL,
        CONSTRAINT UX_IdempotencyKey UNIQUE (idempotencyKey, userId, endpoint)
    );

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.IdempotencyKey') AND name = N'IX_IdempotencyKey_createdAt')
    CREATE INDEX IX_IdempotencyKey_createdAt ON dbo.IdempotencyKey (createdAt);
GO

-- ======================================================================
-- 202612221030_create_osm01.sql
-- ======================================================================
PRINT N'▶ 202612221030_create_osm01.sql';
GO
/* 代碼對照表 osm01，取代 pstbm20 作為部門清單（ApiSpec/Dept/DeptList.md）。可重複執行。
   - 部門：osm01_category = 'DEPT'、osm01_culture = 'zh_tw'；osm01_no 是部門代號，與 psppm01.Pp01_dept 相同；osm01_data_status = 'Y' 為使用中。
   - 查詢都以主鍵前段 (osm01_category, osm01_no) 篩選，不另加索引。
   - 部門資料只新增主鍵不存在的列，已存在的不覆寫。 */
IF OBJECT_ID(N'dbo.osm01', N'U') IS NULL
    CREATE TABLE dbo.osm01 (
        osm01_category    varchar(50)   NOT NULL,
        osm01_no          varchar(10)   NOT NULL,
        osm01_type        char(1)       NOT NULL,
        osm01_name        nvarchar(100) NOT NULL,
        osm01_data_status char(1)       NOT NULL,
        osm01_sorted      int           NOT NULL,
        osm01_culture     char(5)       NOT NULL,
        CONSTRAINT PK_osm01 PRIMARY KEY (osm01_category, osm01_no, osm01_type, osm01_culture)
    );
GO

INSERT INTO dbo.osm01 (osm01_category, osm01_no, osm01_type, osm01_name, osm01_data_status, osm01_sorted, osm01_culture)
SELECT v.osm01_category, v.osm01_no, v.osm01_type, v.osm01_name, v.osm01_data_status, v.osm01_sorted, v.osm01_culture
FROM (VALUES
    ('DEPT', 'D001',   '', N'董事長室', 'Y', 1, 'zh_tw'),
    ('DEPT', 'D002',   '', N'管理部', 'Y', 2, 'zh_tw'),
    ('DEPT', 'D003',   '', N'稽核室', 'Y', 3, 'zh_tw'),
    ('DEPT', 'D004',   '', N'人力資源部', 'Y', 4, 'zh_tw'),
    ('DEPT', 'D005',   '', N'行政總務部', 'Y', 5, 'zh_tw'),
    ('DEPT', 'D006',   '', N'會計部', 'Y', 6, 'zh_tw'),
    ('DEPT', 'D007',   '', N'出納部', 'Y', 7, 'zh_tw'),
    ('DEPT', 'D008',   '', N'財務部', 'Y', 8, 'zh_tw'),
    ('DEPT', 'D009',   '', N'資訊部', 'Y', 9, 'zh_tw'),
    ('DEPT', 'D011',   '', N'導領部', 'Y', 11, 'zh_tw'),
    ('DEPT', 'D012',   '', N'交通事業部', 'Y', 12, 'zh_tw'),
    ('DEPT', 'D013',   '', N'顧客關係部', 'Y', 13, 'zh_tw'),
    ('DEPT', 'D014',   '', N'證照服務部', 'Y', 14, 'zh_tw'),
    ('DEPT', 'D015',   '', N'機場服務部', 'Y', 15, 'zh_tw'),
    ('DEPT', 'D016',   '', N'票務部', 'Y', 16, 'zh_tw'),
    ('DEPT', 'D017',   '', N'國際訂房部', 'Y', 17, 'zh_tw'),
    ('DEPT', 'D018',   '', N'紐澳部', 'Y', 18, 'zh_tw'),
    ('DEPT', 'D019',   '', N'東南亞部', 'Y', 19, 'zh_tw'),
    ('DEPT', 'D020',   '', N'美加部', 'Y', 20, 'zh_tw'),
    ('DEPT', 'D021',   '', N'櫃台服務部', 'Y', 21, 'zh_tw'),
    ('DEPT', 'D023',   '', N'東北亞部', 'Y', 23, 'zh_tw'),
    ('DEPT', 'D024',   '', N'歐洲部', 'Y', 24, 'zh_tw'),
    ('DEPT', 'D025',   '', N'批售部', 'Y', 25, 'zh_tw'),
    ('DEPT', 'D026',   '', N'公商差旅部', 'Y', 26, 'zh_tw'),
    ('DEPT', 'D028',   '', N'訂房部', 'Y', 28, 'zh_tw'),
    ('DEPT', 'D032',   '', N'門市業務部', 'Y', 32, 'zh_tw'),
    ('DEPT', 'D033',   '', N'電子商務部', 'Y', 33, 'zh_tw'),
    ('DEPT', 'D037',   '', N'行銷企劃部', 'Y', 37, 'zh_tw'),
    ('DEPT', 'D040',   '', N'主題旅遊部', 'Y', 40, 'zh_tw'),
    ('DEPT', 'D041',   '', N'會獎業務部', 'Y', 41, 'zh_tw'),
    ('DEPT', 'D044',   '', N'產品部', 'Y', 44, 'zh_tw'),
    ('DEPT', 'D046',   '', N'會獎活動部', 'Y', 46, 'zh_tw'),
    ('DEPT', 'D048',   '', N'行銷部', 'Y', 48, 'zh_tw'),
    ('DEPT', 'D049',   '', N'法務部', 'Y', 49, 'zh_tw'),
    ('DEPT', 'D050',   '', N'保險部', 'Y', 50, 'zh_tw'),
    ('DEPT', 'D056',   '', N'入境部', 'Y', 56, 'zh_tw'),
    ('DEPT', 'D062',   '', N'國旅行銷部', 'Y', 62, 'zh_tw'),
    ('DEPT', 'D063',   '', N'OP部', 'Y', 63, 'zh_tw'),
    ('DEPT', 'D064',   '', N'AO部', 'Y', 64, 'zh_tw'),
    ('DEPT', 'D066',   '', N'票券部', 'Y', 66, 'zh_tw'),
    ('DEPT', 'D068',   '', N'自由行部', 'Y', 68, 'zh_tw'),
    ('DEPT', 'D073',   '', N'社群經營部', 'Y', 73, 'zh_tw'),
    ('DEPT', 'D074',   '', N'視覺設計部', 'Y', 74, 'zh_tw'),
    ('DEPT', 'D080',   '', N'資通規劃部', 'Y', 80, 'zh_tw'),
    ('DEPT', 'D085',   '', N'內容部', 'Y', 85, 'zh_tw'),
    ('DEPT', 'D087',   '', N'社群發展部', 'Y', 87, 'zh_tw'),
    ('DEPT', 'D089',   '', N'醫療事業服務部', 'Y', 89, 'zh_tw'),
    ('DEPT', 'D090',   '', N'公務機關服務部', 'Y', 90, 'zh_tw'),
    ('DEPT', 'D093',   '', N'會展事業服務部', 'Y', 93, 'zh_tw'),
    ('DEPT', 'D098',   '', N'專案產品部', 'Y', 98, 'zh_tw'),
    ('DEPT', 'D101',   '', N'公關行銷部', 'Y', 101, 'zh_tw'),
    ('DEPT', 'D104',   '', N'會獎業務一部', 'Y', 104, 'zh_tw'),
    ('DEPT', 'D105',   '', N'會獎業務二部', 'Y', 105, 'zh_tw'),
    ('DEPT', 'D106',   '', N'社群網路部', 'Y', 106, 'zh_tw'),
    ('DEPT', 'D107',   '', N'大陸部', 'Y', 107, 'zh_tw'),
    ('DEPT', 'D108',   '', N'港澳部', 'Y', 108, 'zh_tw'),
    ('DEPT', 'D110',   '', N'專案執行一部', 'Y', 110, 'zh_tw'),
    ('DEPT', 'D111',   '', N'專案執行二部', 'Y', 111, 'zh_tw'),
    ('DEPT', 'D112',   '', N'專案執行三部', 'Y', 112, 'zh_tw'),
    ('DEPT', 'D113',   '', N'專案執行四部', 'Y', 113, 'zh_tw'),
    ('DEPT', 'D115',   '', N'商業模式部', 'Y', 115, 'zh_tw'),
    ('DEPT', 'D117',   '', N'酒店採購部', 'Y', 117, 'zh_tw'),
    ('DEPT', 'D119',   '', N'GIT團產部', 'Y', 119, 'zh_tw'),
    ('DEPT', 'D120',   '', N'FIT元件產品部', 'Y', 120, 'zh_tw'),
    ('DEPT', 'D121',   '', N'通路部', 'Y', 121, 'zh_tw'),
    ('DEPT', 'D122',   '', N'管理本部', 'Y', 122, 'zh_tw'),
    ('DEPT', 'D123',   '', N'舊金山事業部', 'Y', 123, 'zh_tw'),
    ('DEPT', 'D125',   '', N'創新中心', 'Y', 125, 'zh_tw'),
    ('DEPT', 'D126',   '', N'產研中心', 'Y', 126, 'zh_tw'),
    ('DEPT', 'D127',   '', N'財經中心', 'Y', 127, 'zh_tw'),
    ('DEPT', 'D129',   '', N'策略發展經營企劃部', 'Y', 129, 'zh_tw'),
    ('DEPT', 'D130',   '', N'目的地旅遊部', 'Y', 130, 'zh_tw'),
    ('DEPT', 'D131',   '', N'營運部', 'Y', 131, 'zh_tw'),
    ('DEPT', 'D132',   '', N'研發部', 'Y', 132, 'zh_tw'),
    ('DEPT', 'D138',   '', N'主題業務部', 'Y', 138, 'zh_tw'),
    ('DEPT', 'D139',   '', N'專案執行五部', 'Y', 139, 'zh_tw'),
    ('DEPT', 'D140',   '', N'股務部', 'Y', 140, 'zh_tw'),
    ('DEPT', 'D144',   '', N'OPERATION TEAM', 'Y', 144, 'zh_tw'),
    ('DEPT', 'D151',   '', N'出境產品部', 'Y', 151, 'zh_tw'),
    ('DEPT', 'D152',   '', N'客製業務部', 'Y', 152, 'zh_tw'),
    ('DEPT', 'D153',   '', N'公商會展二部', 'Y', 153, 'zh_tw'),
    ('DEPT', 'D154',   '', N'直售部', 'Y', 154, 'zh_tw'),
    ('DEPT', 'D156',   '', N'新創網經營企劃部', 'Y', 156, 'zh_tw'),
    ('DEPT', 'D158',   '', N'平台發展部', 'Y', 158, 'zh_tw'),
    ('DEPT', 'D489',   '', N'數據分析部', 'Y', 160, 'zh_tw'),
    ('DEPT', 'D490',   '', N'3C社群中心部', 'Y', 161, 'zh_tw'),
    ('DEPT', 'D491',   '', N'電子商務經營部', 'Y', 162, 'zh_tw'),
    ('DEPT', 'D493',   '', N'媒體採購部', 'Y', 164, 'zh_tw'),
    ('DEPT', 'D494',   '', N'聯盟營銷部', 'Y', 165, 'zh_tw'),
    ('DEPT', 'D495',   '', N'客戶經營部', 'Y', 166, 'zh_tw'),
    ('DEPT', 'D497',   '', N'數位發展部', 'Y', 168, 'zh_tw'),
    ('DEPT', 'D499',   '', N'渠道行銷經營部', 'Y', 170, 'zh_tw'),
    ('DEPT', 'D503',   '', N'網路行銷部', 'Y', 174, 'zh_tw'),
    ('DEPT', 'D506',   '', N'小客車部', 'Y', 177, 'zh_tw'),
    ('DEPT', 'D513',   '', N'活動部', 'Y', 184, 'zh_tw'),
    ('DEPT', 'D515',   '', N'業務部', 'Y', 186, 'zh_tw'),
    ('DEPT', 'D523',   '', N'互動系統部', 'Y', 194, 'zh_tw'),
    ('DEPT', 'D537',   '', N'經營管理部', 'Y', 208, 'zh_tw'),
    ('DEPT', 'D543',   '', N'財務管理部', 'Y', 214, 'zh_tw'),
    ('DEPT', 'D546',   '', N'旅遊服務部', 'Y', 217, 'zh_tw'),
    ('DEPT', 'D551',   '', N'海外經營企劃部', 'Y', 222, 'zh_tw'),
    ('DEPT', 'D553',   '', N'雄獅行銷經營企劃部', 'Y', 224, 'zh_tw'),
    ('DEPT', 'D554',   '', N'欣傳媒經營企劃部', 'Y', 225, 'zh_tw'),
    ('DEPT', 'D555',   '', N'傑森經營企劃部', 'Y', 226, 'zh_tw'),
    ('DEPT', 'D556',   '', N'GIT經營企劃部', 'Y', 227, 'zh_tw'),
    ('DEPT', 'D557',   '', N'FIT經營企劃部', 'Y', 228, 'zh_tw'),
    ('DEPT', 'D558',   '', N'直售經營企劃部', 'Y', 229, 'zh_tw'),
    ('DEPT', 'D562',   '', N'元件產品行銷部', 'Y', 233, 'zh_tw'),
    ('DEPT', 'D564',   '', N'門市行銷部', 'Y', 235, 'zh_tw'),
    ('DEPT', 'D565',   '', N'主題產品行銷部', 'Y', 236, 'zh_tw'),
    ('DEPT', 'D567',   '', N'獎勵旅遊部', 'Y', 238, 'zh_tw'),
    ('DEPT', 'D568',   '', N'大陸經營企劃部', 'Y', 239, 'zh_tw'),
    ('DEPT', 'D569',   '', N'公商會展部', 'Y', 240, 'zh_tw'),
    ('DEPT', 'D570',   '', N'交通部', 'Y', 241, 'zh_tw'),
    ('DEPT', 'D571',   '', N'專案服務一部', 'Y', 242, 'zh_tw'),
    ('DEPT', 'D572',   '', N'專案服務二部', 'Y', 243, 'zh_tw'),
    ('DEPT', 'D574',   '', N'國際服務部', 'Y', 245, 'zh_tw'),
    ('DEPT', 'D576',   '', N'國旅經營企劃部', 'Y', 247, 'zh_tw'),
    ('DEPT', 'D577',   '', N'批售經營企劃部', 'Y', 248, 'zh_tw'),
    ('DEPT', 'D578',   '', N'雄獅資訊經營企劃部', 'Y', 249, 'zh_tw'),
    ('DEPT', 'D585',   '', N'團產部', 'Y', 256, 'zh_tw'),
    ('DEPT', 'D587',   '', N'專案服務三部', 'Y', 258, 'zh_tw'),
    ('DEPT', 'D590',   '', N'欣講堂部', 'Y', 261, 'zh_tw'),
    ('DEPT', 'D591',   '', N'社群部', 'Y', 262, 'zh_tw'),
    ('DEPT', 'D592',   '', N'達人部', 'Y', 263, 'zh_tw'),
    ('DEPT', 'D593',   '', N'交通經營企劃部', 'Y', 264, 'zh_tw'),
    ('DEPT', 'D597',   '', N'商務會獎部', 'Y', 268, 'zh_tw'),
    ('DEPT', 'D598',   '', N'高爾夫旅遊部', 'Y', 269, 'zh_tw'),
    ('DEPT', 'D599',   '', N'SDT部', 'Y', 270, 'zh_tw'),
    ('DEPT', 'D600',   '', N'知識管理部', 'Y', 271, 'zh_tw'),
    ('DEPT', 'D603',   '', N'營運模型建置部', 'Y', 274, 'zh_tw'),
    ('DEPT', 'D604',   '', N'市場研調部', 'Y', 275, 'zh_tw'),
    ('DEPT', 'D605',   '', N'科技應用部', 'Y', 276, 'zh_tw'),
    ('DEPT', 'D606',   '', N'營運模式部', 'Y', 277, 'zh_tw'),
    ('DEPT', 'D607',   '', N'規劃與人才發展部', 'Y', 278, 'zh_tw'),
    ('DEPT', 'D611',   '', N'台灣部', 'Y', 282, 'zh_tw'),
    ('DEPT', 'D612',   '', N'國際部', 'Y', 283, 'zh_tw'),
    ('DEPT', 'D613',   '', N'日本部', 'Y', 284, 'zh_tw'),
    ('DEPT', 'D614',   '', N'企業合作部', 'Y', 285, 'zh_tw'),
    ('DEPT', 'D616',   '', N'產品AO部', 'Y', 287, 'zh_tw'),
    ('DEPT', 'D617',   '', N'通路AO部', 'Y', 288, 'zh_tw'),
    ('DEPT', 'D618',   '', N'行銷AO部', 'Y', 289, 'zh_tw'),
    ('DEPT', 'D619',   '', N'標準部', 'Y', 290, 'zh_tw'),
    ('DEPT', 'D621',   '', N'專案服務四部', 'Y', 292, 'zh_tw'),
    ('DEPT', 'D623',   '', N'經營分析部', 'Y', 294, 'zh_tw'),
    ('DEPT', 'D624',   '', N'BPM發展部', 'Y', 295, 'zh_tw'),
    ('DEPT', 'D626',   '', N'光一營業部', 'Y', 297, 'zh_tw'),
    ('DEPT', 'D627',   '', N'共樂遊營業部', 'Y', 298, 'zh_tw'),
    ('DEPT', 'D0001',  '', N'保保事業部', 'Y', 299, 'zh_tw'),
    ('DEPT', 'D0004',  '', N'業務一部', 'Y', 302, 'zh_tw'),
    ('DEPT', 'D0005',  '', N'業務二部', 'Y', 303, 'zh_tw'),
    ('DEPT', 'D0006',  '', N'欣食旅經營企劃部', 'Y', 304, 'zh_tw'),
    ('DEPT', 'D0007',  '', N'系列產品部', 'Y', 305, 'zh_tw'),
    ('DEPT', 'D0008',  '', N'地接產品部', 'Y', 306, 'zh_tw'),
    ('DEPT', 'D0009',  '', N'批售業務部', 'Y', 307, 'zh_tw'),
    ('DEPT', 'D0010',  '', N'北美經營企劃部', 'Y', 308, 'zh_tw'),
    ('DEPT', 'D0011',  '', N'高端旅遊部', 'Y', 309, 'zh_tw'),
    ('DEPT', 'D0012',  '', N'客戶關係部', 'Y', 310, 'zh_tw'),
    ('DEPT', 'D0015',  '', N'批售行銷部', 'Y', 313, 'zh_tw'),
    ('DEPT', 'D0016',  '', N'OCU行銷部', 'Y', 314, 'zh_tw'),
    ('DEPT', 'D0017',  '', N'公商會展一部', 'Y', 315, 'zh_tw'),
    ('DEPT', 'D0018',  '', N'公商會展三部', 'Y', 316, 'zh_tw'),
    ('DEPT', 'D0019',  '', N'欣食旅管理部', 'Y', 317, 'zh_tw'),
    ('DEPT', 'D0020',  '', N'目的地事業部', 'Y', 318, 'zh_tw'),
    ('DEPT', 'D0021',  '', N'出境事業部', 'Y', 319, 'zh_tw'),
    ('DEPT', 'D0024',  '', N'出境事業一部', 'Y', 322, 'zh_tw'),
    ('DEPT', 'D0025',  '', N'出境事業二部', 'Y', 323, 'zh_tw'),
    ('DEPT', 'D0026',  '', N'出境事業三部', 'Y', 324, 'zh_tw'),
    ('DEPT', 'D0027',  '', N'直票部AIR Only', 'Y', 325, 'zh_tw'),
    ('DEPT', 'D0028',  '', N'商品發展部', 'Y', 326, 'zh_tw'),
    ('DEPT', 'D0029',  '', N'客製產品部', 'Y', 327, 'zh_tw'),
    ('DEPT', 'D0034',  '', N'加盟平台發展部', 'Y', 332, 'zh_tw'),
    ('DEPT', 'D0035',  '', N'經營企劃部', 'Y', 333, 'zh_tw'),
    ('DEPT', 'D0036',  '', N'總管理部', 'Y', 334, 'zh_tw'),
    ('DEPT', 'D0040',  '', N'多元發展部', 'Y', 338, 'zh_tw'),
    ('DEPT', 'D0041',  '', N'前端設計部', 'Y', 339, 'zh_tw'),
    ('DEPT', 'D0042',  '', N'數據發展部', 'Y', 340, 'zh_tw'),
    ('DEPT', 'D0043',  '', N'網站經營部', 'Y', 341, 'zh_tw'),
    ('DEPT', 'D0045',  '', N'公商會展四部', 'Y', 343, 'zh_tw'),
    ('DEPT', 'D0046',  '', N'新餐飲營業部', 'Y', 344, 'zh_tw'),
    ('DEPT', 'D0047',  '', N'主題旅遊一部', 'Y', 345, 'zh_tw'),
    ('DEPT', 'D0048',  '', N'主題旅遊二部', 'Y', 346, 'zh_tw'),
    ('DEPT', 'D0049',  '', N'主題旅遊三部', 'Y', 347, 'zh_tw'),
    ('DEPT', 'D0050',  '', N'顧客服務體驗部', 'Y', 348, 'zh_tw'),
    ('DEPT', 'D0051',  '', N'目的地管理部', 'Y', 349, 'zh_tw'),
    ('DEPT', 'D0052',  '', N'企服一部', 'Y', 350, 'zh_tw'),
    ('DEPT', 'D0053',  '', N'企服二部', 'Y', 351, 'zh_tw'),
    ('DEPT', 'D0054',  '', N'企服三部', 'Y', 352, 'zh_tw'),
    ('DEPT', 'D0055',  '', N'企服四部', 'Y', 353, 'zh_tw'),
    ('DEPT', 'D0056',  '', N'企服五部', 'Y', 354, 'zh_tw'),
    ('DEPT', 'D0057',  '', N'企服六部', 'Y', 355, 'zh_tw'),
    ('DEPT', 'D0058',  '', N'企服七部', 'Y', 356, 'zh_tw'),
    ('DEPT', 'D0059',  '', N'企服八部', 'Y', 357, 'zh_tw'),
    ('DEPT', 'D0060',  '', N'企服經營企劃部', 'Y', 358, 'zh_tw'),
    ('DEPT', 'D0061',  '', N'場域服務部', 'Y', 359, 'zh_tw'),
    ('DEPT', 'D0064',  '', N'媒體關係部', 'Y', 362, 'zh_tw'),
    ('DEPT', 'D0065',  '', N'交通樞紐服務部', 'Y', 363, 'zh_tw'),
    ('DEPT', 'D0067',  '', N'品牌策略部', 'Y', 365, 'zh_tw'),
    ('DEPT', 'D0068',  '', N'主題旅遊四部', 'Y', 366, 'zh_tw'),
    ('DEPT', 'D0069',  '', N'主題旅遊五部', 'Y', 367, 'zh_tw'),
    ('DEPT', 'D0070',  '', N'營業部', 'Y', 368, 'zh_tw'),
    ('DEPT', 'D0072',  '', N'通路事業部', 'Y', 370, 'zh_tw'),
    ('DEPT', 'D0073',  '', N'FT經營企劃部', 'Y', 371, 'zh_tw'),
    ('DEPT', 'D0074',  '', N'投資策略部', 'Y', 372, 'zh_tw'),
    ('DEPT', 'D0076',  '', N'旅宿發展部', 'Y', 374, 'zh_tw'),
    ('DEPT', 'D0077',  '', N'視覺設計一部', 'Y', 375, 'zh_tw'),
    ('DEPT', 'D0078',  '', N'視覺設計二部', 'Y', 376, 'zh_tw'),
    ('DEPT', 'D0079',  '', N'創新發展部', 'Y', 377, 'zh_tw'),
    ('DEPT', 'D0080',  '', N'傑森貿易經營企劃部', 'Y', 378, 'zh_tw'),
    ('DEPT', 'D0081',  '', N'商品開發部', 'Y', 379, 'zh_tw'),
    ('DEPT', 'D0082',  '', N'倉儲管理部', 'Y', 380, 'zh_tw'),
    ('DEPT', 'D0083',  '', N'通路服務部', 'Y', 381, 'zh_tw'),
    ('DEPT', 'D0084',  '', N'欣人堂部', 'Y', 382, 'zh_tw'),
    ('DEPT', 'D0086',  '', N'元件通路部', 'Y', 384, 'zh_tw'),
    ('DEPT', 'D0087',  '', N'策展活動部', 'Y', 385, 'zh_tw'),
    ('DEPT', 'D0089',  '', N'國旅產品部', 'Y', 387, 'zh_tw'),
    ('DEPT', 'D0090',  '', N'商空開發部', 'Y', 388, 'zh_tw'),
    ('DEPT', 'D0093',  '', N'專案企劃部', 'Y', 391, 'zh_tw'),
    ('DEPT', 'D0094',  '', N'金沙湖畔', 'Y', 392, 'zh_tw'),
    ('DEPT', 'D0095',  '', N'整合行銷傳播部', 'Y', 393, 'zh_tw'),
    ('DEPT', 'D0096',  '', N'全球事業發展部', 'Y', 394, 'zh_tw'),
    ('DEPT', 'D0097',  '', N'再保險部', 'Y', 395, 'zh_tw'),
    ('DEPT', 'D0098',  '', N'供應商服務部', 'Y', 396, 'zh_tw'),
    ('DEPT', 'D0099',  '', N'營銷部', 'Y', 397, 'zh_tw'),
    ('DEPT', 'D0100',  '', N'欣食旅營業部', 'Y', 398, 'zh_tw'),
    ('DEPT', 'D0101',  '', N'目的地產品部', 'Y', 399, 'zh_tw'),
    ('DEPT', 'D0102',  '', N'場域經營部', 'Y', 400, 'zh_tw'),
    ('DEPT', 'D0103',  '', N'品牌部', 'Y', 401, 'zh_tw'),
    ('DEPT', 'D0104',  '', N'影音部', 'Y', 402, 'zh_tw'),
    ('DEPT', 'D0105',  '', N'活動企劃部', 'Y', 403, 'zh_tw'),
    ('DEPT', 'D0106',  '', N'產品三部', 'Y', 404, 'zh_tw'),
    ('DEPT', 'D0107',  '', N'國內鐵道部', 'Y', 405, 'zh_tw'),
    ('DEPT', 'D0108',  '', N'離島部', 'Y', 406, 'zh_tw'),
    ('DEPT', 'D0110',  '', N'維修部', 'Y', 408, 'zh_tw'),
    ('DEPT', 'D0111',  '', N'個人保險部', 'Y', 409, 'zh_tw'),
    ('DEPT', 'D0112',  '', N'企業團險部', 'Y', 410, 'zh_tw'),
    ('DEPT', 'D0114',  '', N'國外鐵道部', 'Y', 412, 'zh_tw'),
    ('DEPT', 'D0115',  '', N'主題旅遊六部', 'Y', 413, 'zh_tw'),
    ('DEPT', 'D0116',  '', N'旅創加速器', 'Y', 414, 'zh_tw'),
    ('DEPT', 'D0117',  '', N'國際鏈結', 'Y', 415, 'zh_tw'),
    ('DEPT', 'D0118',  '', N'人才孵化器', 'Y', 416, 'zh_tw'),
    ('DEPT', 'D0120',  '', N'企業及機構服務部', 'Y', 418, 'zh_tw'),
    ('DEPT', 'D0124',  '', N'業務管理部', 'Y', 422, 'zh_tw'),
    ('DEPT', 'D0125',  '', N'行政作業部', 'Y', 423, 'zh_tw'),
    ('DEPT', 'D0126',  '', N'營運企劃部', 'Y', 424, 'zh_tw'),
    ('DEPT', 'D0127',  '', N'壽險業務發展部', 'Y', 425, 'zh_tw'),
    ('DEPT', 'D0128',  '', N'鐵道服務體驗部', 'Y', 426, 'zh_tw'),
    ('DEPT', 'D0131',  '', N'目的地事業二部', 'Y', 429, 'zh_tw'),
    ('DEPT', 'D0132',  '', N'目的地事業一部', 'Y', 430, 'zh_tw'),
    ('DEPT', 'D0133',  '', N'行政部', 'Y', 431, 'zh_tw'),
    ('DEPT', 'D0134',  '', N'企業服務部', 'Y', 432, 'zh_tw'),
    ('DEPT', 'D0135',  '', N'永續發展室', 'Y', 433, 'zh_tw'),
    ('DEPT', 'D0136',  '', N'理賠部', 'Y', 434, 'zh_tw'),
    ('DEPT', 'D0137',  '', N'企業財產保險部', 'Y', 435, 'zh_tw'),
    ('DEPT', 'D0138',  '', N'通路業務發展部', 'Y', 436, 'zh_tw'),
    ('DEPT', 'D0139',  '', N'資安暨個資管理室', 'Y', 437, 'zh_tw'),
    ('DEPT', 'D0140',  '', N'CRM部', 'Y', 438, 'zh_tw'),
    ('DEPT', 'D0141',  '', N'稽核部', 'Y', 439, 'zh_tw'),
    ('DEPT', 'D0142',  '', N'線上營運部', 'Y', 440, 'zh_tw'),
    ('DEPT', 'D0143',  '', N'資通技術與安全部', 'Y', 441, 'zh_tw'),
    ('DEPT', 'D0144',  '', N'旅遊營運系統部', 'Y', 442, 'zh_tw'),
    ('DEPT', 'D0145',  '', N'互動科技與數位體驗部', 'Y', 443, 'zh_tw'),
    ('DEPT', 'D0146',  '', N'旅遊科技部', 'Y', 444, 'zh_tw'),
    ('DEPT', 'D0147',  '', N'營運管理系統部', 'Y', 445, 'zh_tw'),
    ('DEPT', 'D0148',  '', N'國際發展部', 'Y', 446, 'zh_tw'),
    ('DEPT', 'D0149',  '', N'系統企劃部', 'Y', 447, 'zh_tw'),
    ('DEPT', 'D0150',  '', N'全球出境產品部', 'Y', 448, 'zh_tw'),
    ('DEPT', 'D0151',  '', N'供應商管理部', 'Y', 449, 'zh_tw'),
    ('DEPT', 'D0152',  '', N'人資AO部', 'Y', 450, 'zh_tw'),
    ('DEPT', 'D0153',  '', N'人資營運與制度發展部', 'Y', 451, 'zh_tw'),
    ('DEPT', 'D0154',  '', N'人才策略與發展部', 'Y', 452, 'zh_tw'),
    ('DEPT', 'D0155',  '', N'批售一部', 'Y', 453, 'zh_tw'),
    ('DEPT', 'D0156',  '', N'批售二部', 'Y', 454, 'zh_tw'),
    ('DEPT', 'D0157',  '', N'批售三部', 'Y', 455, 'zh_tw'),
    ('DEPT', 'D0158',  '', N'脈絡服務部', 'Y', 456, 'zh_tw'),
    ('DEPT', 'D0159',  '', N'資安部', 'Y', 457, 'zh_tw'),
    ('DEPT', 'D0160',  '', N'OMAR酒貨通路部', 'Y', 458, 'zh_tw'),
    ('DEPT', 'D0161',  '', N'南投酒廠營運部', 'Y', 459, 'zh_tw'),
    ('DEPT', 'D0163',  '', N'技術產品部', 'Y', 461, 'zh_tw'),
    ('DEPT', 'D0164',  '', N'全球資訊科技開發部', 'Y', 462, 'zh_tw'),
    ('DEPT', 'D0165',  '', N'場域開發部', 'Y', 463, 'zh_tw'),
    ('DEPT', 'D0166',  '', N'批售四部', 'Y', 464, 'zh_tw'),
    ('DEPT', 'D0167',  '', N'企業保險部', 'Y', 465, 'zh_tw'),
    ('DEPT', 'D0168',  '', N'資安與系統架構服務部', 'Y', 466, 'zh_tw'),
    ('DEPT', 'D0169',  '', N'軟體架構維運部', 'Y', 467, 'zh_tw'),
    ('DEPT', 'D0170',  '', N'軟體工程開發部', 'Y', 468, 'zh_tw'),
    ('DEPT', 'D0171',  '', N'數據與AI研發部', 'Y', 469, 'zh_tw'),
    ('DEPT', 'D0172',  '', N'企業應用系統部', 'Y', 470, 'zh_tw'),
    ('DEPT', 'D0173',  '', N'高端旅遊與企業差旅技術部', 'Y', 471, 'zh_tw'),
    ('DEPT', 'D0174',  '', N'前線部署工程部', 'Y', 472, 'zh_tw'),
    ('DEPT', 'D0175',  '', N'技術產品管理部', 'Y', 473, 'zh_tw'),
    ('DEPT', 'D0176',  '', N'全球旅遊平台技術部', 'Y', 474, 'zh_tw'),
    ('DEPT', 'D0177',  '', N'內容中心', 'Y', 475, 'zh_tw'),
    ('DEPT', 'D0178',  '', N'大陸產品部', 'Y', 476, 'zh_tw'),
    ('DEPT', 'D0179',  '', N'短線產品部', 'Y', 477, 'zh_tw')
) AS v (osm01_category, osm01_no, osm01_type, osm01_name, osm01_data_status, osm01_sorted, osm01_culture)
WHERE NOT EXISTS (
    SELECT 1 FROM dbo.osm01 o
    WHERE o.osm01_category = v.osm01_category AND o.osm01_no = v.osm01_no
      AND o.osm01_type = v.osm01_type AND o.osm01_culture = v.osm01_culture);
GO

-- ======================================================================
-- 202612231100_add_index_ReportDetail_date.sql
-- ======================================================================
PRINT N'▶ 202612231100_add_index_ReportDetail_date.sql';
GO
/* 報表明細依資料來源與日期查詢用的索引。可重複執行。
   - IX_ReportDetailDailyTrans_dataSource_transactionDate：ReportTransSalesDetail 查一個交易日的明細。
   - IX_ReportDetailDailyBording_dataSource_boardingDate：ReportBoardingSalesDetail 查一個乘車日的明細。
   兩張表原本只有主鍵，查一天的明細要掃整張表。 */
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.ReportDetailDailyTrans') AND name = N'IX_ReportDetailDailyTrans_dataSource_transactionDate')
    CREATE INDEX IX_ReportDetailDailyTrans_dataSource_transactionDate ON dbo.ReportDetailDailyTrans (dataSource, transactionDate);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.ReportDetailDailyBording') AND name = N'IX_ReportDetailDailyBording_dataSource_boardingDate')
    CREATE INDEX IX_ReportDetailDailyBording_dataSource_boardingDate ON dbo.ReportDetailDailyBording (dataSource, boardingDate);
GO

PRINT N'✓ 全部完成';
GO
