#:property PublishAot=false

// 台鐵 TRH API 連線探測（獨立小程式，不依賴主程式與私有套件）
// 加密流程與 CENTCTRLAPI 的 ApiClientHelper / AesHelper 相同：
//   AES-256-GCM 加密 body；AES 金鑰以台鐵 RSA 公鑰 OAEP-SHA256 加密；回應以同一把 AES 金鑰 + 回傳 IV 解密
// 預設只打 TRH105 querySellingSta（唯讀查詢，不改任何資料），只送一次、不重試。
//
// 用法：dotnet run tools/trh_probe/probe.cs
//   環境變數 TRH_BASE_URL、TRH_KEY_PATH 可覆寫

using System.Net.Http.Json;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

var root = Path.GetFullPath(Path.Combine(AppContext.GetData("EntryPointFileDirectoryPath") as string ?? ".", "..", ".."));
var baseUrl = Environment.GetEnvironmentVariable("TRH_BASE_URL")
    ?? "https://t4service-ext.sit.railway.gov.tw/tra-service-ext/trhagent/";
var keyPath = Environment.GetEnvironmentVariable("TRH_KEY_PATH")
    ?? Path.Combine(root, "server_repo/LionTech.InAPI.CENTCTRLAPI/Infrastructure/HttpClients/Keys/sit_lionTravel_public_key.pem");
const string path = "querySellingSta";
const string transCode = "TRH105";
const string extSrcId = "lionTravel";
const string bodyJson = "{}";

Console.WriteLine($"→ POST {baseUrl}{path}  ({transCode}, extSrcId={extSrcId})");
Console.WriteLine($"  key: {keyPath}");

// 1. 產生 AES 金鑰與 IV，金鑰以台鐵公鑰加密
var aesKey = RandomNumberGenerator.GetBytes(32);
var iv = RandomNumberGenerator.GetBytes(12);
using var rsa = RSA.Create();
rsa.ImportFromPem(File.ReadAllText(keyPath));
var encryptKey = Convert.ToBase64String(rsa.Encrypt(aesKey, RSAEncryptionPadding.OaepSHA256));

// 2. AES-GCM 加密 body（cipher + tag）
var plain = Encoding.UTF8.GetBytes(bodyJson);
var cipher = new byte[plain.Length];
var tag = new byte[16];
using (var gcm = new AesGcm(aesKey, 16)) gcm.Encrypt(iv, plain, cipher, tag);
var encBody = Convert.ToBase64String([.. cipher, .. tag]);

var request = new
{
    header = new { transCode, extSrcId, encryptKey, iv = Convert.ToBase64String(iv) },
    body = encBody
};

// 3. 送出（只送一次）
using var http = new HttpClient { BaseAddress = new Uri(baseUrl), Timeout = TimeSpan.FromSeconds(20) };
HttpResponseMessage res;
try
{
    res = await http.PostAsync(path, JsonContent.Create(request));
}
catch (Exception ex)
{
    Console.WriteLine($"✗ 連線失敗：{ex.GetType().Name}: {ex.Message}{(ex.InnerException is null ? "" : " / " + ex.InnerException.Message)}");
    return 2;
}

var raw = await res.Content.ReadAsStringAsync();
Console.WriteLine($"← HTTP {(int)res.StatusCode} {res.ReasonPhrase}, {raw.Length} chars, content-type={res.Content.Headers.ContentType}");

if (raw.Contains("<html", StringComparison.OrdinalIgnoreCase))
{
    Console.WriteLine("✗ 回傳 HTML（疑似 WAF／IP 白名單拒絕）：");
    Console.WriteLine(raw.Length > 600 ? raw[..600] + " ..." : raw);
    return 1;
}

JsonDocument doc;
try { doc = JsonDocument.Parse(raw); }
catch { Console.WriteLine("✗ 非 JSON 回應：" + (raw.Length > 600 ? raw[..600] : raw)); return 1; }

var header = doc.RootElement.GetProperty("header");
var msgCode = header.TryGetProperty("msgCode", out var mc) ? mc.GetString() : null;
var msgDesc = header.TryGetProperty("msgDesc", out var md) ? md.GetString() : null;
Console.WriteLine($"  header.msgCode={msgCode}  msgDesc={msgDesc}");

if (msgCode != "000000")
{
    Console.WriteLine("✗ 台鐵回業務錯誤（連線與加密格式已被受理，但請求被拒）");
    return 1;
}

// 4. 解密回應 body
var respIv = Convert.FromBase64String(header.GetProperty("iv").GetString()!);
var all = Convert.FromBase64String(doc.RootElement.GetProperty("body").GetString()!);
var rc = all[..^16];
var rt = all[^16..];
var outPlain = new byte[rc.Length];
using (var gcm = new AesGcm(aesKey, 16)) gcm.Decrypt(respIv, rc, rt, outPlain);
var decrypted = Encoding.UTF8.GetString(outPlain);

using var body = JsonDocument.Parse(decrypted);
var count = body.RootElement.TryGetProperty("sellingStaDetail", out var list) && list.ValueKind == JsonValueKind.Array
    ? list.GetArrayLength() : -1;
Console.WriteLine($"✓ 成功：解密後 sellingStaDetail 共 {count} 筆");
Console.WriteLine("  前 300 字：" + (decrypted.Length > 300 ? decrypted[..300] + " ..." : decrypted));
return 0;
