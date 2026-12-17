在 Railway 專案實作權限管理（前端程式在 `project_railway/`，`CLAUDE.md`、`PLAN.md`、`DEV_SETUP.md`、`design/`、`notes/`、`mock_server/` 在專案根目錄）。

依據文件（都在本專案之外，只讀不改）：

- 前端規劃：`/Users/jophiel/DATA/web/www/Lion/railway_server/docs/PERMISSION_FRONTEND_PLAN.md`。這是實作的主要依據，先完整讀過。
- 權限模型與規則：同目錄的 `PERMISSION_PLAN.md`，規劃裡引用到的章節再讀。
- API 規格：`/Users/jophiel/DATA/web/www/Lion/railway_server/server_repo/ApiSpec/`。欄位、型別、錯誤碼以規格為準：`Auth/Login.md`、`Permission/`、`Role/`、`User/`、`Dept/`、`Audit/`，權限代碼在 `common/permissions.md`，錯誤碼在 `common/envelope.md`，代碼表在 `common/codes.md`。
- 前端開發環境的 proxy 分流：`/Users/jophiel/DATA/web/www/Lion/railway_server/docs/STRANGLER_PLAN.md` 5.3。

規劃與規格有衝突、或規劃沒寫到而需要決定的地方，先停下來問我，不要自行假設。規劃第 8 節的待確認項目：第 1 項（未登錄說明頁的文案）先放佔位文字並在回報中列出；第 2 項（取消需求單的範圍）不處理，取消鈕照規劃以部門判斷。

照下列順序進行，每個階段完成後回報、等我確認再進下一階段：

1. 準備：照 `CLAUDE.md` 的 Git 規則從 `develop` 切 `feature/<名稱>`。依規劃第 9 節把內容搬進 Railway（`CLAUDE.md`、`PLAN.md`、`design/DEVIATIONS.md`、`notes/`），並設定 vite proxy 與 `package.json` 的開發指令（`/api/v2` 轉本機主程式 `127.0.0.1:6704`、其他轉 mock_server；另一個指令兩者都轉測試主機，測試主機網址用環境變數，不寫死），更新 `DEV_SETUP.md`、`mock_server/README.md`。mock_server 不加任何 v2 API。
2. 登入與取得權限（規劃第 2 節）：登入改呼叫 `/api/v2/auth/login`（POST、JSON）；`AppBootstrap` 加入 `permission/mine`；快取與過期、`S4031` 整頁擋下、`S4030` 重取權限；`session.js` 的 `SCHEMA` 遞增。
3. 權限判斷（規劃第 3 節）：`src/domain/` 的權限判斷與範圍判斷函式（含過渡期以組別判斷的規則）、權限代碼常數檔，以及單元測試。
4. 側欄、路由、按鈕（規劃第 4、5 節）：路由與側欄的權限、沒有權限頁、預設頁、麵包屑；各畫面按鈕的隱藏、停用與提示，取代現有 `canOperate` 的用法。車位需求列表與需求明細改呼叫新版 `/api/v2/request/list`、`/api/v2/request/detail`（規格 `Requests/RequestList.md`、`Requests/RequestDetail.md`），以 `applicantDeptId` 判斷範圍；改之前先比對規格與現有舊版的欄位差異並回報。
5. 管理頁（規劃第 6 節）：角色管理、使用者管理、異動紀錄三頁，用設計系統既有元件，版面與文案記入 `design/DEVIATIONS.md`。
6. E2E（規劃第 7 節）。

後端：本機開發時我會啟動後端主程式（6704）、SQL Server 與 serp_mock；serp_mock 接受任何員編登入，超級管理者員編 `260488`。要測不同權限組合時，以超級管理者在管理頁建立角色、登錄測試員編並指派。登入者的主要部門由後端依員編從員工資料表取得，自訂的測試員編沒有主要部門；要測同部門範圍，在管理頁指派額外部門。組別來自 serp_mock 的 `/Users/jophiel/DATA/web/www/Lion/railway_server/serp_mock/users.json`（未列出的員編都是 `TEST`），要測過渡期的同組判斷而需要不同組別時，告訴我要設定的員編與組別，由我修改。後端程式在另一個 repo，不要修改；發現後端行為與規格不符時記下來回報給我。
