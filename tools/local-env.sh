#!/usr/bin/env bash
# 本機覆寫設定（ASP.NET Core 的 Section__Key 環境變數格式），由 run-local.sh 與 test-local.sh 共用。
# 使用方式：先設定 ROOT（工作區根目錄），再 source 本檔。不改 repo 的 appsettings。

FILEROOT="$ROOT/_data/fileroot/"     # Logging:File:Path：log 與上傳檔根目錄（程式以字串串接，須以 / 結尾）
mkdir -p "$FILEROOT" "$ROOT/netpages"

export ASPNETCORE_ENVIRONMENT=Development

# DB（MRP 程式未使用，不覆寫）
export CENTCTRLAPI__connectionString="${CENTCTRLAPI_CONN_ENCRYPTED:-}"

# 路徑（原為 Windows C:\ / E:\）
export Logging__File__Path="$FILEROOT"
export Settings__LayoutTempPath="$ROOT/netpages"

# 外部服務 → 本機 mock
export SerpVerification__BaseUrl="http://127.0.0.1:6705/Home/SSOLoginAuthorizationResult"
export TRH__BaseUrl="http://127.0.0.1:6706/tra-service-ext/trhagent/"
export TRH__KeyName="$ROOT/trh_mock/keys/local_public.pem"   # AesHelper 遇絕對路徑會直接採用

# SFTP：本機可連到台鐵測試區 SFTP，為免本機誤傳檔案到共用測試環境，指向不存在的本機埠，讓上傳直接失敗
export TRHSftp__Host="127.0.0.1"
export TRHSftp__Port="2222"

# Redis：repo 設定指向測試區 K8s 內網，本機連不到 → 改用本機 Homebrew Redis
#   defaultDatabase=1 與其他專案隔開；ENV=local 決定 key 字首（centctrl 限流／監控 key 不會與他處混用）
export Redis__ConnectionString="127.0.0.1:6379,abortConnect=false,defaultDatabase=1"
export Redis__ENV="local"

# 通知：全部關閉，避免本機錯誤推到測試區 Teams 頻道
export TeamsWebhook__Enabled=false
export TeamsWebhookInternal__Enabled=false
export TeamsWebhookInternal__CurrentBaseUrl="http://127.0.0.1:6704/api"
export Logging__Teams__Webhook=""
