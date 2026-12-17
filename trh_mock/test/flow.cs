#:property PublishAot=false

// trh_mock 端對端測試：用與主程式相同的加密方式，依序打 14 支 API 並檢查結果
// 用法：先啟動 trh_mock，再執行  dotnet run trh_mock/test/flow.cs
// 會先呼叫 /_mock/reset 清空 mock 狀態

using System.Net.Http.Json;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

var dir = AppContext.GetData("EntryPointFileDirectoryPath") as string ?? ".";
var baseUrl = Environment.GetEnvironmentVariable("TRH_MOCK_URL") ?? "http://127.0.0.1:6706";
var pubPem = File.ReadAllText(Path.Combine(dir, "..", "keys", "local_public.pem"));
var http = new HttpClient { BaseAddress = new Uri(baseUrl + "/tra-service-ext/trhagent/"), Timeout = TimeSpan.FromSeconds(30) };
int pass = 0, fail = 0;
long txSeq = 0;
string Tx() => "0000000002" + DateTime.Now.ToString("yyyyMMdd") + (DateTime.Now.Ticks % 1_000_000_000_000 + ++txSeq).ToString("D18");
string Now() => DateTime.Now.AddSeconds(-10).ToString("yyyyMMddHHmmss");
void Check(string name, bool ok, string detail = "")
{
    if (ok) pass++; else fail++;
    Console.WriteLine($"{(ok ? "✓" : "✗")} {name}{(detail == "" ? "" : "  " + detail)}");
}

await new HttpClient().PostAsync(baseUrl + "/_mock/reset", null);

var boarding = DateTime.Today.AddDays(5).ToString("yyyyMMdd");
var extOrderNo = Guid.NewGuid().ToString();

// TRH105
var (h, b, _) = await Call("querySellingSta", "TRH105", new JsonObject());
Check("TRH105 查可販售車站", h == "000000" && b!["sellingStaDetail"]!.AsArray().Count > 200, $"{b?["sellingStaDetail"]?.AsArray().Count} 站，isCommonSta={b?["sellingStaDetail"]?[0]?["isCommonSta"]?.ToJsonString()}");

// TRH009
(h, b, _) = await Call("queryAvailableSeat", "TRH009", new JsonObject
{
    ["creatorIp"] = "127.0.0.1", ["sellingWindow"] = "LOCAL", ["boardingDate"] = boarding,
    ["startStaCode"] = "1000", ["endStaCode"] = "4220", ["ticketCount"] = 2, ["qryTimeMode"] = 0,
    ["startDateTime"] = boarding + "060000", ["endDateTime"] = boarding + "140000",
});
Check("TRH009 查餘座", h == "000000" && b!["avalSeatDetails"]!.AsArray().Count > 0, $"{b?["avalSeatDetails"]?.AsArray().Count} 班");

// TRH001
(h, b, _) = await Call("createTktOrder", "TRH001", new JsonObject
{
    ["creatorIp"] = "127.0.0.1", ["sellingWindow"] = "LOCAL", ["holidayId"] = "20261126000001",
    ["extOrderNo"] = extOrderNo, ["extTransactionNo"] = Tx(), ["extTxTime"] = Now(),
    ["customerId"] = "A123456789", ["tktCnt"] = 2,
    ["schDetails"] = new JsonArray(new JsonObject
    {
        ["trnNos"] = new JsonArray("111"), ["boardingDate"] = boarding, ["startStaCode"] = "1000", ["endStaCode"] = "4220",
    }),
});
var sch = b?["schDetails"]?[0];
var traOrderNo = sch?["traOrderNo"]?.GetValue<string>();
var seats = sch?["tktOrderSeatDetails"]?.AsArray();
Check("TRH001 訂票", h == "000000" && seats?.Count == 2 && sch!["tktOrderStatus"]!.GetValue<int>() == 25, $"traOrderNo={traOrderNo}");

// TRH001 重複 extOrderNo → S10119
(h, _, _) = await Call("createTktOrder", "TRH001", new JsonObject
{
    ["extOrderNo"] = extOrderNo, ["extTransactionNo"] = Tx(), ["tktCnt"] = 1,
    ["schDetails"] = new JsonArray(new JsonObject { ["boardingDate"] = boarding, ["startStaCode"] = "1000", ["endStaCode"] = "4220" }),
});
Check("TRH001 重複訂單編號 → S10119", h == "S10119", h);

// TRH002
var confirmTx = Tx();
(h, b, _) = await Call("confirmTktOrder", "TRH002", new JsonObject
{
    ["creatorIp"] = "127.0.0.1", ["sellingWindow"] = "LOCAL", ["extOrderNo"] = extOrderNo,
    ["extTransactionNo"] = confirmTx, ["extTxTime"] = Now(),
    ["schDetails"] = new JsonArray(new JsonObject
    {
        ["traOrderNo"] = traOrderNo,
        ["seatDetails"] = new JsonArray(
            new JsonObject { ["seatUUID"] = seats![0]!["seatUUID"]!.GetValue<string>(), ["psgrType"] = 1 },
            new JsonObject { ["seatUUID"] = seats[1]!["seatUUID"]!.GetValue<string>(), ["psgrType"] = 2 }),
    }),
});
var seat0 = b?["schDetails"]?[0]?["tktOrderSeatDetails"]?[0];
var seat1 = b?["schDetails"]?[0]?["tktOrderSeatDetails"]?[1];
Check("TRH002 確認訂票", h == "000000" && seat0?["tktNo"] is not null && seat1!["tktPrice"]!.GetValue<int>() == 292,
    $"tktNo={seat0?["tktNo"]} 全票={seat0?["tktPrice"]} 孩童={seat1?["tktPrice"]}");

// TRH002 重送同交易序號 → S10120
(h, _, _) = await Call("confirmTktOrder", "TRH002", new JsonObject { ["extOrderNo"] = extOrderNo, ["extTransactionNo"] = confirmTx, ["schDetails"] = new JsonArray() });
Check("TRH002 重複交易序號 → S10120", h == "S10120", h);

// TRH006 / TRH007 換票種（孩童 → 敬老）
JsonObject ExchangeBody(bool confirm) => new()
{
    ["creatorIp"] = "127.0.0.1", ["sellingWindow"] = "LOCAL", ["extOrderNo"] = extOrderNo,
    ["extTransactionNo"] = confirm ? Tx() : null, ["extTxTime"] = confirm ? Now() : null,
    ["schDetails"] = new JsonArray(new JsonObject
    {
        ["traOrderNo"] = traOrderNo,
        ["exchangeSeatDetailParams"] = new JsonArray(new JsonObject
        {
            ["seatUUID"] = seat1!["seatUUID"]!.GetValue<string>(), ["tktNo"] = seat1["tktNo"]!.GetValue<string>(), ["psgrType"] = 1,
        }),
    }),
};
(h, b, _) = await Call("exchangeTicketCalcOnly", "TRH006", ExchangeBody(false));
var ex = b?["schDetails"]?[0]?["seatDetails"]?[0];
Check("TRH006 換票種試算", h == "000000" && ex!["diffTktPrice"]!.GetValue<int>() == 291, $"psgrType {ex?["psgrTypeO"]}→{ex?["psgrType"]} diff={ex?["diffTktPrice"]}");
(h, b, _) = await Call("exchangeTicketConfirm", "TRH007", ExchangeBody(true));
var newTkt = b?["schDetails"]?[0]?["seatDetails"]?[0]?["tktNo"]?.GetValue<string>();
Check("TRH007 換票種確認", h == "000000" && newTkt is not null && newTkt != seat1!["tktNo"]!.GetValue<string>(), $"新票號={newTkt}");

// TRH004 / TRH005 退票（第 1 張）
JsonObject RefundBody(bool confirm) => new()
{
    ["creatorIp"] = "127.0.0.1", ["sellingWindow"] = "LOCAL", ["extOrderNo"] = extOrderNo,
    ["extTransactionNo"] = confirm ? Tx() : null, ["extTxTime"] = confirm ? Now() : null,
    ["schDetails"] = new JsonArray(new JsonObject
    {
        ["traOrderNo"] = traOrderNo,
        ["refundSeatDetailParams"] = new JsonArray(new JsonObject
        {
            ["seatUUID"] = seat0!["seatUUID"]!.GetValue<string>(), ["tktNo"] = seat0["tktNo"]!.GetValue<string>(),
        }),
    }),
};
(h, b, _) = await Call("refundTicketCalcOnly", "TRH004", RefundBody(false));
var rf = b?["schDetails"]?[0]?["seatDetails"]?[0];
Check("TRH004 退票試算", h == "000000" && rf!["finalPrice"]!.GetValue<int>() == 563, $"票價={rf?["refundTktPrice"]} 手續費={rf?["refundFee"]} 實退={rf?["finalPrice"]}");
(h, b, _) = await Call("refundTicketConfirm", "TRH005", RefundBody(true));
Check("TRH005 退票確認", h == "000000" && b!["schDetails"]![0]!["seatDetails"]![0]!["tktSeatStatus"]!.GetValue<int>() == 8);
(h, _, _) = await Call("refundTicketConfirm", "TRH005", RefundBody(true));
Check("TRH005 重複退票 → S00405", h == "S00405", h);

// TRH008
(h, b, _) = await Call("queryTktOrder", "TRH008", new JsonObject { ["creatorIp"] = "127.0.0.1", ["sellingWindow"] = "LOCAL", ["extOrderNo"] = extOrderNo });
var q = b?["schDetails"]?[0]?["tktOrderSeatDetails"]?.AsArray();
Check("TRH008 查訂單", h == "000000" && q?[0]?["refundAmount"] is not null && q?[1]?["originalPsgrType"] is not null,
    $"座位狀態={string.Join(",", q?.Select(x => x?["tktSeatStatus"]) ?? [])}");
(h, _, _) = await Call("queryTktOrder", "TRH008", new JsonObject { ["extOrderNo"] = Guid.NewGuid().ToString() });
Check("TRH008 查無訂單 → S10118", h == "S10118", h);

// TRH003 取消（另建一筆）
var ext2 = Guid.NewGuid().ToString();
(h, b, _) = await Call("createTktOrder", "TRH001", new JsonObject
{
    ["extOrderNo"] = ext2, ["extTransactionNo"] = Tx(), ["customerId"] = "B123456789", ["tktCnt"] = 1,
    ["schDetails"] = new JsonArray(new JsonObject { ["trnNos"] = new JsonArray("113"), ["boardingDate"] = boarding, ["startStaCode"] = "1000", ["endStaCode"] = "4220" }),
});
var tra2 = b?["schDetails"]?[0]?["traOrderNo"]?.GetValue<string>();
(h, b, _) = await Call("cancelTktOrder", "TRH003", new JsonObject
{
    ["extOrderNo"] = ext2, ["extTransactionNo"] = Tx(), ["schDetails"] = new JsonArray(new JsonObject { ["traOrderNo"] = tra2 }),
});
Check("TRH003 取消訂票", h == "000000" && b!["schDetails"]![0]!["tktOrderStatus"]!.GetValue<int>() == 26);

// TRH101~104
(h, b, _) = await Call("createHoliday4Agency", "TRH101", new JsonObject
{
    ["holidayScheduleDetail"] = new JsonObject { ["holidayOrigId"] = "LOCAL-001", ["theme"] = "測試行程", ["isPublish"] = true, ["minPrice"] = 1000 },
});
var holidayId = b?["holidayId"]?.GetValue<string>();
Check("TRH101 傳入行程", h == "000000" && holidayId?.Length == 14, $"holidayId={holidayId}");
(h, b, _) = await Call("queryHoliday4Agency", "TRH102", new JsonObject { ["holidayId"] = holidayId });
Check("TRH102 查行程審核", h == "000000" && b!["holidayScheduleDetail"]!["theme"]!.GetValue<string>() == "測試行程",
    $"applyStatus={b?["holidayScheduleDetail"]?["applyStatus"]} isPublish={b?["holidayScheduleDetail"]?["isPublish"]?.ToJsonString()}");
(h, b, _) = await Call("createVideo4Agency", "TRH103", new JsonObject { ["holidayVideoDetail"] = new JsonObject { ["theme"] = "測試影音" } });
var videoId = b?["videoId"]?.GetValue<string>();
Check("TRH103 傳入影音", h == "000000" && videoId?.Length == 14, $"videoId={videoId}");
(h, b, _) = await Call("queryVideo4Agency", "TRH104", new JsonObject { ["videoId"] = videoId });
Check("TRH104 查影音審核", h == "000000" && b!["holidayVideoDetail"]!["theme"]!.GetValue<string>() == "測試影音");

// 錯誤情境：未知車站、錯誤 transCode
(h, _, _) = await Call("queryAvailableSeat", "TRH009", new JsonObject { ["startStaCode"] = "9999", ["endStaCode"] = "1000", ["ticketCount"] = 1, ["qryTimeMode"] = 0 });
Check("TRH009 車站代碼錯誤 → S00018", h == "S00018", h);
(h, _, _) = await Call("querySellingSta", "TRH009", new JsonObject());
Check("transCode 與路徑不符 → S72011", h == "S72011", h);

Console.WriteLine($"\n通過 {pass}，失敗 {fail}");
return fail == 0 ? 0 : 1;

// ---- 與主程式 ApiClientHelper 相同的加解密 ----
async Task<(string msgCode, JsonNode? body, string raw)> Call(string path, string transCode, JsonObject body)
{
    var key = RandomNumberGenerator.GetBytes(32);
    var iv = RandomNumberGenerator.GetBytes(12);
    using var rsa = RSA.Create();
    rsa.ImportFromPem(pubPem);
    var plain = Encoding.UTF8.GetBytes(body.ToJsonString());
    var cipher = new byte[plain.Length];
    var tag = new byte[16];
    using (var g = new AesGcm(key, 16)) g.Encrypt(iv, plain, cipher, tag);
    var req = new
    {
        header = new { transCode, extSrcId = "lionTravel", encryptKey = Convert.ToBase64String(rsa.Encrypt(key, RSAEncryptionPadding.OaepSHA256)), iv = Convert.ToBase64String(iv) },
        body = Convert.ToBase64String([.. cipher, .. tag]),
    };
    var res = await http.PostAsync(path, JsonContent.Create(req));
    var raw = await res.Content.ReadAsStringAsync();
    var doc = JsonNode.Parse(raw)!;
    var msgCode = doc["header"]!["msgCode"]!.GetValue<string>();
    if (msgCode != "000000" || doc["body"] is null) return (msgCode, null, raw);
    var all = Convert.FromBase64String(doc["body"]!.GetValue<string>());
    var outPlain = new byte[all.Length - 16];
    using (var g = new AesGcm(key, 16)) g.Decrypt(Convert.FromBase64String(doc["header"]!["iv"]!.GetValue<string>()), all[..^16], all[^16..], outPlain);
    var json = Encoding.UTF8.GetString(outPlain).Replace("\"true\"", "true").Replace("\"false\"", "false"); // 同主程式
    return (msgCode, JsonNode.Parse(json), raw);
}
