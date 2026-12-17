#:sdk Microsoft.NET.Sdk.Web
#:property PublishAot=false

// 台鐵 TRH API 假服務（僅供本機離線開發）
// - 電文格式、加解密與台鐵規格 26.11.1 相同（docs/trh_spec/TRH_API_MOCK_REF.md）
// - 使用自產 RSA 金鑰：主程式以 keys/local_public.pem 加密 AES 金鑰，本服務以 keys/local_private.pem 解開
// - 訂單／行程／影音存在 data/state.json，TRH001 建立的訂單可接著做 002 確認、004/005 退票、006/007 換票、008 查詢
// - 情境（業務錯誤、WAF、500、逾時）由 scenarios.json 控制，每次請求重新讀取
//
// 啟動：dotnet run trh_mock/app.cs      （預設 http://127.0.0.1:6706）

using System.Security.Cryptography;
using System.Text;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.Unicode;

var dir = AppContext.GetData("EntryPointFileDirectoryPath") as string ?? Directory.GetCurrentDirectory();
var url = Environment.GetEnvironmentVariable("TRH_MOCK_URL") ?? "http://127.0.0.1:6706";
const string BasePath = "/tra-service-ext/trhagent";

var rsa = RSA.Create();
rsa.ImportFromPem(File.ReadAllText(Path.Combine(dir, "keys", "local_private.pem")));
var stations = JsonNode.Parse(File.ReadAllText(Path.Combine(dir, "data", "stations.json")))!.AsArray();
var stationCodes = stations.Select(s => s!["staCode"]!.GetValue<string>()).ToHashSet();
var store = new Store(Path.Combine(dir, "data", "state.json"));
var scenarioPath = Path.Combine(dir, "scenarios.json");
var scenarioCounters = new Dictionary<string, int>();
DateTime scenarioStamp = default;

var jsonOut = new JsonSerializerOptions { Encoder = JavaScriptEncoder.Create(UnicodeRanges.All) };

var paths = new Dictionary<string, string>
{
    ["createTktOrder"] = "TRH001", ["confirmTktOrder"] = "TRH002", ["cancelTktOrder"] = "TRH003",
    ["refundTicketCalcOnly"] = "TRH004", ["refundTicketConfirm"] = "TRH005",
    ["exchangeTicketCalcOnly"] = "TRH006", ["exchangeTicketConfirm"] = "TRH007",
    ["queryTktOrder"] = "TRH008", ["queryAvailableSeat"] = "TRH009",
    ["createHoliday4Agency"] = "TRH101", ["queryHoliday4Agency"] = "TRH102",
    ["createVideo4Agency"] = "TRH103", ["queryVideo4Agency"] = "TRH104",
    ["querySellingSta"] = "TRH105",
};

var builder = WebApplication.CreateBuilder(args);
builder.Logging.SetMinimumLevel(LogLevel.Warning);
var app = builder.Build();

app.MapGet("/", () => Results.Text(
    $"TRH mock is running.\nPOST {BasePath}/{{path}}\npaths: {string.Join(", ", paths.Select(p => $"{p.Key}({p.Value})"))}\n" +
    $"orders={store.Orders.Count} holidays={store.Holidays.Count} videos={store.Videos.Count}\n" +
    "POST /_mock/reset 清空 state.json"));

app.MapPost("/_mock/reset", () => { store.Reset(); Log("RESET", "-", "state.json 已清空"); return Results.Text("reset"); });

app.MapPost(BasePath + "/{path}", async (string path, HttpContext ctx) =>
{
    var raw = await new StreamReader(ctx.Request.Body).ReadToEndAsync();
    var scenarios = LoadScenarios();
    if (scenarios["latencyMs"]?.GetValue<int>() is int lat && lat > 0) await Task.Delay(lat);

    if (!paths.TryGetValue(path, out var expectedCode))
        return Results.NotFound($"unknown path: {path}");

    // 1. 解析外層電文
    JsonNode? req;
    try { req = JsonNode.Parse(raw); } catch { req = null; }
    var hdr = req?["header"];
    var transCode = hdr?["transCode"]?.GetValue<string>();
    var extSrcId = hdr?["extSrcId"]?.GetValue<string>();
    if (hdr is null || req?["body"] is null)
        return Fail(null, expectedCode, "S72011", "傳入的參數有誤或空值（電文格式錯誤）");

    // 2. 解 AES 金鑰與 body
    byte[] aesKey;
    JsonNode body;
    try
    {
        aesKey = rsa.Decrypt(Convert.FromBase64String(hdr["encryptKey"]!.GetValue<string>()), RSAEncryptionPadding.OaepSHA256);
        var iv = Convert.FromBase64String(hdr["iv"]!.GetValue<string>());
        var all = Convert.FromBase64String(req!["body"]!.GetValue<string>());
        var plain = new byte[all.Length - 16];
        using (var gcm = new AesGcm(aesKey, 16)) gcm.Decrypt(iv, all[..^16], all[^16..], plain);
        body = JsonNode.Parse(Encoding.UTF8.GetString(plain)) ?? new JsonObject();
    }
    catch (Exception ex)
    {
        Log(expectedCode, path, $"解密失敗：{ex.GetType().Name} {ex.Message}");
        return Fail(null, expectedCode, "S72011", "傳入的參數有誤或空值（解密失敗）");
    }
    Log(expectedCode, path, "REQ " + Trunc(body.ToJsonString(jsonOut), 400));

    if (transCode != expectedCode)
        return Fail(aesKey, expectedCode, "S72011", $"transCode 與路徑不符（{transCode} ≠ {expectedCode}）");
    if (extSrcId != "lionTravel")
        return Fail(aesKey, expectedCode, "S00147", "此來源代碼不允許使用此功能");

    // 3. 情境
    var sc = PickScenario(scenarios, expectedCode);
    var mode = sc?["mode"]?.GetValue<string>() ?? "success";
    switch (mode)
    {
        case "error":
            return Fail(aesKey, expectedCode, sc!["msgCode"]?.GetValue<string>() ?? "S72011", sc["msgDesc"]?.GetValue<string>() ?? "mock 錯誤");
        case "waf":
            Log(expectedCode, path, "→ WAF 拒絕頁");
            return Results.Content("<html><head><title>Request Rejected</title></head><body>The requested URL was rejected. Please consult with your administrator.<br><br>Your support ID is: 0000000000000000000</body></html>", "text/html");
        case "http500":
            Log(expectedCode, path, "→ HTTP 500");
            return Results.StatusCode(500);
        case "timeout":
            var sec = sc!["delaySeconds"]?.GetValue<int>() ?? 30;
            Log(expectedCode, path, $"→ 延遲 {sec} 秒");
            await Task.Delay(TimeSpan.FromSeconds(sec));
            break;
    }

    // 4. 業務處理
    Result r;
    try
    {
        lock (store) r = expectedCode switch
        {
            "TRH001" => Trh001(body),
            "TRH002" => Trh002(body),
            "TRH003" => Trh003(body),
            "TRH004" => TrhRefund(body, confirm: false),
            "TRH005" => TrhRefund(body, confirm: true),
            "TRH006" => TrhExchange(body, confirm: false),
            "TRH007" => TrhExchange(body, confirm: true),
            "TRH008" => Trh008(body),
            "TRH009" => Trh009(body),
            "TRH101" => TrhApply(body, "holidayScheduleDetail", "holidayId", store.Holidays),
            "TRH102" => TrhQueryApply(body, "holidayScheduleDetail", "holidayId", store.Holidays),
            "TRH103" => TrhApply(body, "holidayVideoDetail", "videoId", store.Videos),
            "TRH104" => TrhQueryApply(body, "holidayVideoDetail", "videoId", store.Videos),
            "TRH105" => Result.Ok(new JsonObject { ["sellingStaDetail"] = stations.DeepClone(), ["errorMsg"] = null }),
            _ => Result.Err("S72011", "未支援"),
        };
        if (r.Body is not null) store.Save();
    }
    catch (MockError e) { r = Result.Err(e.Code, e.Message); }

    if (r.Body is null) return Fail(aesKey, expectedCode, r.Code, r.Desc);
    if (scenarios["boolAsString"]?.GetValue<bool>() == true) BoolToString(r.Body);
    return Ok(aesKey, expectedCode, r.Body);

    // ---- 回應組裝 ----
    IResult Ok(byte[] key, string code, JsonNode b)
    {
        var json = b.ToJsonString(jsonOut);
        Log(code, path, "RES 000000 " + Trunc(json, 400));
        var iv = RandomNumberGenerator.GetBytes(12);
        var plain = Encoding.UTF8.GetBytes(json);
        var cipher = new byte[plain.Length];
        var tag = new byte[16];
        using (var gcm = new AesGcm(key, 16)) gcm.Encrypt(iv, plain, cipher, tag);
        return Json(new JsonObject
        {
            ["header"] = Header("000000", "執行成功", iv),
            ["body"] = Convert.ToBase64String([.. cipher, .. tag]),
        });
    }

    IResult Fail(byte[]? key, string code, string msgCode, string msgDesc)
    {
        Log(code, path, $"RES {msgCode} {msgDesc}");
        return Json(new JsonObject { ["header"] = Header(msgCode, msgDesc, RandomNumberGenerator.GetBytes(12)) });
    }
});

app.Run(url);

// ======================= 業務邏輯 =======================

Result Trh001(JsonNode b)
{
    var extOrderNo = Req(b, "extOrderNo", "S10121", "外部系統ID或外部系統訂單編號為空值");
    CheckTx(b);
    var tktCnt = b["tktCnt"]?.GetValue<int>() ?? 0;
    if (tktCnt is < 1 or > 99) throw new MockError("S72011", "傳入的參數有誤或空值（tktCnt）");
    var schs = b["schDetails"]?.AsArray();
    if (schs is null || schs.Count == 0) throw new MockError("S00137", "參數未輸入（schDetails）");
    if (store.Orders.Select(p => p.Value).Any(o => o!["extOrderNo"]!.GetValue<string>() == extOrderNo))
        throw new MockError("S10119", "外部系統訂單編號重複");

    var outSch = new JsonArray();
    foreach (var s in schs)
    {
        var start = Station(s!["startStaCode"], "S10042", "起站代碼輸入錯誤");
        var end = Station(s["endStaCode"], "S10043", "到站代碼輸入錯誤");
        var date = s["boardingDate"]?.GetValue<string>() ?? throw new MockError("SY0042", "乘車日期不正確");
        if (!DateTime.TryParseExact(date, "yyyyMMdd", null, System.Globalization.DateTimeStyles.None, out var d))
            throw new MockError("SY0042", "乘車日期不正確");
        var trnNo = s["trnNos"]?.AsArray().FirstOrDefault()?.GetValue<string>() ?? "111";
        var dep = d.Date.AddHours(8).AddMinutes(Math.Abs(trnNo.GetHashCode()) % 600);
        var order = new JsonObject
        {
            ["traOrderNo"] = "N" + Guid.NewGuid().ToString(),
            ["extOrderNo"] = extOrderNo,
            ["holidayId"] = b["holidayId"]?.GetValue<string>(),
            ["customerId"] = b["customerId"]?.GetValue<string>(),
            ["trnNo"] = trnNo,
            ["trnClass"] = "3",
            ["oriStaDepTime"] = Fmt(dep),
            ["dstStaArrTime"] = Fmt(dep.AddMinutes(135)),
            ["startStaCode"] = start,
            ["endStaCode"] = end,
            ["tktOrderStatus"] = 25,
            ["payDeadline"] = Fmt(DateTime.Now.AddMinutes(30)),
            ["refundDeadline"] = Fmt(dep),
            ["exchangeDeadline"] = Fmt(dep),
            ["lastExtTransactionNo"] = b["extTransactionNo"]?.GetValue<string>(),
            ["lastTraTransactionNo"] = Guid.NewGuid().ToString(),
            ["seats"] = new JsonArray(Enumerable.Range(0, tktCnt).Select(i => (JsonNode)new JsonObject
            {
                ["seatUUID"] = Guid.NewGuid().ToString(),
                ["tktSeatStatus"] = 23,
                ["carNo"] = (3 + i / 50).ToString(),
                ["seatNo"] = (10 + i % 50).ToString(),
                ["psgrType"] = 0, ["tktPrice"] = 0, ["equivalentPrice"] = 0,
                ["tktNo"] = null, ["carbonEmission"] = null, ["qrCode"] = null,
            }).ToArray()),
        };
        store.Orders[order["traOrderNo"]!.GetValue<string>()] = order;
        outSch.Add(OrderOut(order, SeatBasic, "payDeadline"));
    }
    UseTx(b);
    return Result.Ok(OrderHead(b, includeTx: false, outSch));
}

Result Trh002(JsonNode b)
{
    Req(b, "extOrderNo", "S10121", "外部系統ID或外部系統訂單編號為空值");
    CheckTx(b);
    var outSch = new JsonArray();
    foreach (var s in Schs(b))
    {
        var o = Order(s!);
        if (o["tktOrderStatus"]!.GetValue<int>() != 25) throw new MockError("S30022", "訂單狀態不允許操作此功能");
        foreach (var sd in s!["seatDetails"]?.AsArray() ?? throw new MockError("SY0226", "座位檔唯一值未輸入"))
        {
            var seat = Seat(o, sd!["seatUUID"]?.GetValue<string>(), null);
            var type = sd["psgrType"]?.GetValue<int>() ?? throw new MockError("S00107", "身分票種未輸入");
            seat["psgrType"] = type;
            seat["tktPrice"] = Price(type);
            seat["equivalentPrice"] = Price(1);
            seat["tktNo"] = TktNo();
            seat["carbonEmission"] = "6.99 kg";
            seat["qrCode"] = Code(60);
            seat["tktSeatStatus"] = 2;
        }
        o["tktOrderStatus"] = 2;
        Touch(o, b);
        outSch.Add(OrderOut(o, SeatFull, "refundDeadline", "exchangeDeadline"));
    }
    UseTx(b);
    return Result.Ok(OrderHead(b, includeTx: true, outSch));
}

Result Trh003(JsonNode b)
{
    Req(b, "extOrderNo", "S10121", "外部系統ID或外部系統訂單編號為空值");
    var outSch = new JsonArray();
    foreach (var s in Schs(b))
    {
        var o = Order(s!);
        if (o["tktOrderStatus"]!.GetValue<int>() != 25) throw new MockError("S70200", "車票狀態不允許取消");
        o["tktOrderStatus"] = 26;
        foreach (var seat in o["seats"]!.AsArray()) seat!["tktSeatStatus"] = 24;
        outSch.Add(OrderOut(o, SeatBasic, "noTrnClass"));
    }
    return Result.Ok(OrderHead(b, includeTx: false, outSch));
}

Result TrhRefund(JsonNode b, bool confirm)
{
    Req(b, "extOrderNo", "S10121", "外部系統ID或外部系統訂單編號為空值");
    if (confirm) CheckTx(b);
    var fee = Cfg()["pricing"]?["refundFee"]?.GetValue<int>() ?? 20;
    var outSch = new JsonArray();
    foreach (var s in Schs(b))
    {
        var o = Order(s!);
        var seatsOut = new JsonArray();
        foreach (var p in s!["refundSeatDetailParams"]?.AsArray() ?? throw new MockError("SY1621", "退票車票座位清單未輸入"))
        {
            var seat = Seat(o, p!["seatUUID"]?.GetValue<string>(), p["tktNo"]?.GetValue<string>() ?? throw new MockError("SY1631", "票號未輸入"));
            if (seat["tktSeatStatus"]!.GetValue<int>() != 2) throw new MockError("S00405", "車票狀態不允許退票");
            var price = seat["tktPrice"]!.GetValue<int>();
            if (confirm)
            {
                seat["tktSeatStatus"] = 8;
                seat["refundTktPrice"] = price; seat["refundFee"] = fee; seat["finalPrice"] = price - fee;
                seat["refundTime"] = Fmt(DateTime.Now);
            }
            seatsOut.Add(new JsonObject
            {
                ["seatUUID"] = seat["seatUUID"]!.GetValue<string>(),
                ["tktSeatStatus"] = seat["tktSeatStatus"]!.GetValue<int>(),
                ["refdReason"] = 100, ["refdRemark"] = "",
                ["refundFee"] = fee,
                ["carNo"] = seat["carNo"]!.GetValue<string>(), ["seatNo"] = seat["seatNo"]!.GetValue<string>(),
                ["psgrType"] = seat["psgrType"]!.GetValue<int>(),
                ["refundTktPrice"] = price, ["finalPrice"] = price - fee,
            });
        }
        if (confirm)
        {
            if (o["seats"]!.AsArray().All(x => x!["tktSeatStatus"]!.GetValue<int>() == 8)) o["tktOrderStatus"] = 8;
            Touch(o, b);
        }
        var so = OrderOut(o, null, "noTrnClass");
        so["seatDetails"] = seatsOut;
        outSch.Add(so);
    }
    if (confirm) UseTx(b);
    return Result.Ok(OrderHead(b, includeTx: confirm, outSch));
}

Result TrhExchange(JsonNode b, bool confirm)
{
    Req(b, "extOrderNo", "S10121", "外部系統ID或外部系統訂單編號為空值");
    if (confirm) CheckTx(b);
    var outSch = new JsonArray();
    foreach (var s in Schs(b))
    {
        var o = Order(s!);
        var seatsOut = new JsonArray();
        foreach (var p in s!["exchangeSeatDetailParams"]?.AsArray() ?? throw new MockError("SY2021", "換票車票座位清單未輸入"))
        {
            var seat = Seat(o, p!["seatUUID"]?.GetValue<string>(), p["tktNo"]?.GetValue<string>() ?? throw new MockError("SY2031", "票號未輸入"));
            if (seat["tktSeatStatus"]!.GetValue<int>() != 2) throw new MockError("S60002", "車票狀態不允許換票");
            var newType = p["psgrType"]?.GetValue<int>() ?? throw new MockError("S72011", "傳入的參數有誤或空值（psgrType）");
            var oldType = seat["psgrType"]!.GetValue<int>();
            if (newType == oldType) throw new MockError("S67004", "傳入的票種相同");
            var oldPrice = seat["tktPrice"]!.GetValue<int>();
            var newPrice = Price(newType);
            var eq = seat["equivalentPrice"]!.GetValue<int>();
            var item = new JsonObject
            {
                ["seatUUID"] = seat["seatUUID"]!.GetValue<string>(),
                ["tktSeatStatus"] = 2,
                ["carNo"] = seat["carNo"]!.GetValue<string>(), ["seatNo"] = seat["seatNo"]!.GetValue<string>(),
                ["psgrType"] = newType, ["tktPrice"] = newPrice, ["equivalentPrice"] = eq,
                ["psgrTypeO"] = oldType, ["tktPriceO"] = oldPrice, ["equivalentPriceO"] = eq,
                ["diffTktPrice"] = newPrice - oldPrice, ["changeFee"] = 0, ["finalPrice"] = newPrice - oldPrice,
            };
            if (confirm)
            {
                seat["originalPsgrType"] = oldType;
                seat["exchangeTime"] = Fmt(DateTime.Now);
                seat["psgrType"] = newType; seat["tktPrice"] = newPrice;
                seat["tktNo"] = TktNo(); seat["qrCode"] = Code(60);
                item["tktNo"] = seat["tktNo"]!.GetValue<string>();
                item["carbonEmission"] = seat["carbonEmission"]?.GetValue<string>();
                item["qrCode"] = seat["qrCode"]!.GetValue<string>();
            }
            seatsOut.Add(item);
        }
        if (confirm) Touch(o, b);
        var so = OrderOut(o, null, "noTrnClass");
        so["seatDetails"] = seatsOut;
        outSch.Add(so);
    }
    if (confirm) UseTx(b);
    return Result.Ok(OrderHead(b, includeTx: confirm, outSch));
}

Result Trh008(JsonNode b)
{
    var extOrderNo = Req(b, "extOrderNo", "SY2406", "查詢訂單傳入參數未輸入");
    var orders = store.Orders.Select(p => p.Value).Where(o => o!["extOrderNo"]!.GetValue<string>() == extOrderNo).ToList();
    if (orders.Count == 0) throw new MockError("S10118", "外部系統訂單編號與票務系統車票訂單號碼無法對應");
    var head = OrderHead(b, includeTx: false, new JsonArray(orders.Select(o => (JsonNode)OrderOut(o!, SeatQuery, "refundDeadline", "exchangeDeadline")).ToArray()));
    head["holidayId"] = orders[0]!["holidayId"]?.GetValue<string>();
    head["extTransactionNo"] = orders[^1]!["lastExtTransactionNo"]?.GetValue<string>();
    head["traTransactionNo"] = orders[^1]!["lastTraTransactionNo"]?.GetValue<string>();
    return Result.Ok(head);
}

Result Trh009(JsonNode b)
{
    var start = Station(b["startStaCode"], "S00018", "車站代碼錯誤");
    var end = Station(b["endStaCode"], "S00018", "車站代碼錯誤");
    var cnt = b["ticketCount"]?.GetValue<int>() ?? 0;
    if (cnt is < 1 or > 9) throw new MockError("S72011", "傳入的參數有誤或空值（ticketCount 須為 1~9）");
    var mode = b["qryTimeMode"]?.GetValue<int>() ?? throw new MockError("SY2631", "查詢時段方式未輸入");
    if (!TryTime(b["startDateTime"], out var from) || !TryTime(b["endDateTime"], out var to))
        throw new MockError("S72011", "傳入的參數有誤或空值（startDateTime／endDateTime）");
    if (from >= to) throw new MockError("SY2638", "查詢開始時間未小於結束時間");

    var list = new JsonArray();
    string[] trains = ["111", "113", "117", "121", "125", "131", "137", "143"];
    var t = from.Date.AddHours(from.Hour).AddMinutes(from.Minute < 20 ? 20 : 80);
    for (var i = 0; t <= to && i < trains.Length; i++, t = t.AddMinutes(90))
    {
        var dep = mode == 0 ? t : t.AddMinutes(-135);
        list.Add(new JsonObject
        {
            ["trnDate"] = dep.ToString("yyyyMMdd"), ["trnNo"] = trains[i],
            ["oriStaDepTime"] = Fmt(dep), ["dstStaArrTime"] = Fmt(dep.AddMinutes(135)),
            ["seatOriStaCode"] = start, ["seatDstStaCode"] = end,
        });
    }
    return Result.Ok(new JsonObject { ["avalSeatDetails"] = list });
}

Result TrhApply(JsonNode b, string detailKey, string idKey, JsonObject table)
{
    var detail = b[detailKey]?.AsObject() ?? throw new MockError("S72011", $"傳入的參數有誤或空值（{detailKey}）");
    var id = detail[idKey]?.GetValue<string>();
    if (!string.IsNullOrEmpty(id))
    {
        var existing = table[id] ?? throw new MockError("S72011", $"查無申請單 {id}");
        var st = existing["applyStatus"]!.GetValue<int>();
        if (st is not (1 or 3)) throw new MockError("O00025", "臺鐵假期行程狀態非草稿或駁回，無法修改。");
    }
    else
    {
        id = DateTime.Now.ToString("yyyyMMdd") + (table.Count + 1).ToString("D6");
    }
    var saved = detail.DeepClone().AsObject();
    saved[idKey] = id;
    saved["applyStatus"] = 2;
    saved["rejectReason"] = null;
    table[id] = saved;
    return Result.Ok(new JsonObject { [idKey] = id, ["errorMsg"] = null });
}

Result TrhQueryApply(JsonNode b, string detailKey, string idKey, JsonObject table)
{
    var id = Req(b, idKey, "S72011", $"傳入的參數有誤或空值（{idKey}）");
    var saved = table[id];
    if (saved is null) return Result.Ok(new JsonObject { [detailKey] = null, ["errorMsg"] = $"查無申請單 {id}" });
    var review = Cfg()["review"];
    var outDetail = saved.DeepClone().AsObject();
    if (review?["applyStatus"] is JsonNode st) outDetail["applyStatus"] = st.GetValue<int>();
    if (review?["rejectReason"] is JsonNode rr) outDetail["rejectReason"] = rr.GetValue<string>();
    return Result.Ok(new JsonObject { [detailKey] = outDetail, ["errorMsg"] = null });
}

// ======================= 共用工具 =======================

JsonObject OrderHead(JsonNode b, bool includeTx, JsonArray schs)
{
    var h = new JsonObject
    {
        ["extSrcId"] = "lionTravel",
        ["holidayId"] = b["holidayId"]?.GetValue<string>() ?? FirstHoliday(schs),
        ["extOrderNo"] = b["extOrderNo"]?.GetValue<string>(),
    };
    if (includeTx)
    {
        h["extTransactionNo"] = b["extTransactionNo"]?.GetValue<string>();
        h["traTransactionNo"] = Guid.NewGuid().ToString();
    }
    h["schDetails"] = schs;
    return h;
}

string? FirstHoliday(JsonArray schs)
{
    var no = schs.FirstOrDefault()?["traOrderNo"]?.GetValue<string>();
    return no is null ? null : store.Orders[no]?["holidayId"]?.GetValue<string>();
}

JsonObject OrderOut(JsonNode o, Func<JsonNode, JsonObject>? seatMap, params string[] extras)
{
    var r = new JsonObject
    {
        ["traOrderNo"] = o["traOrderNo"]!.GetValue<string>(),
        ["customerId"] = o["customerId"]?.GetValue<string>(),
        ["trnNo"] = o["trnNo"]!.GetValue<string>(),
    };
    if (!extras.Contains("noTrnClass")) r["trnClass"] = o["trnClass"]!.GetValue<string>();
    foreach (var k in new[] { "oriStaDepTime", "dstStaArrTime" }) r[k] = o[k]!.GetValue<string>();
    r["tktOrderStatus"] = o["tktOrderStatus"]!.GetValue<int>();
    r["startStaCode"] = o["startStaCode"]!.GetValue<string>();
    r["endStaCode"] = o["endStaCode"]!.GetValue<string>();
    foreach (var k in extras.Where(e => e != "noTrnClass")) r[k] = o[k]?.GetValue<string>();
    if (seatMap is not null)
        r["tktOrderSeatDetails"] = new JsonArray(o["seats"]!.AsArray().Select(s => (JsonNode)seatMap(s!)).ToArray());
    return r;
}

JsonObject SeatBasic(JsonNode s) => new()
{
    ["seatUUID"] = s["seatUUID"]!.GetValue<string>(), ["tktSeatStatus"] = s["tktSeatStatus"]!.GetValue<int>(),
    ["carNo"] = s["carNo"]!.GetValue<string>(), ["seatNo"] = s["seatNo"]!.GetValue<string>(),
};

JsonObject SeatFull(JsonNode s)
{
    var r = SeatBasic(s);
    r["psgrType"] = s["psgrType"]!.GetValue<int>();
    r["tktPrice"] = s["tktPrice"]!.GetValue<int>();
    r["equivalentPrice"] = s["equivalentPrice"]!.GetValue<int>();
    r["tktNo"] = s["tktNo"]?.GetValue<string>();
    r["carbonEmission"] = s["carbonEmission"]?.GetValue<string>();
    r["qrCode"] = s["qrCode"]?.GetValue<string>();
    return r;
}

// TRH008：規格另有退換票欄位（主程式目前未讀取）
JsonObject SeatQuery(JsonNode s)
{
    var r = SeatFull(s);
    foreach (var k in new[] { "refundFee", "originalPsgrType" })
        if (s[k] is JsonNode v) r[k] = v.GetValue<int>();
    if (s["refundTktPrice"] is JsonNode rp) { r["refundAmount"] = rp.GetValue<int>(); r["actualRefundAmount"] = s["finalPrice"]!.GetValue<int>(); }
    foreach (var k in new[] { "refundTime", "exchangeTime" })
        if (s[k] is JsonNode v) r[k] = v.GetValue<string>();
    return r;
}

IEnumerable<JsonNode?> Schs(JsonNode b)
{
    var a = b["schDetails"]?.AsArray();
    if (a is null || a.Count == 0) throw new MockError("SY9012", "訂單明細清單不正確");
    return a;
}

JsonNode Order(JsonNode s)
{
    var no = s["traOrderNo"]?.GetValue<string>() ?? throw new MockError("SY0216", "車票訂單號碼未輸入");
    return store.Orders[no] ?? throw new MockError("S53101", "查無車票訂單紀錄");
}

JsonNode Seat(JsonNode o, string? uuid, string? tktNo)
{
    if (string.IsNullOrEmpty(uuid)) throw new MockError("SY0226", "座位檔唯一值未輸入");
    var seat = o["seats"]!.AsArray().FirstOrDefault(x => x!["seatUUID"]!.GetValue<string>() == uuid)
               ?? throw new MockError("S30019", "查無座位檔資料");
    if (tktNo is not null && seat["tktNo"]?.GetValue<string>() != tktNo) throw new MockError("S31006", "查無車票資料");
    return seat;
}

void Touch(JsonNode o, JsonNode b)
{
    o["lastExtTransactionNo"] = b["extTransactionNo"]?.GetValue<string>() ?? o["lastExtTransactionNo"]?.GetValue<string>();
    o["lastTraTransactionNo"] = Guid.NewGuid().ToString();
}

void CheckTx(JsonNode b)
{
    var tx = b["extTransactionNo"]?.GetValue<string>();
    if (string.IsNullOrEmpty(tx) || tx.Length != 36 || !tx.All(char.IsDigit)) throw new MockError("SY9002", "外部系統交易序號不正確");
    if (store.UsedTx.Any(x => x!.GetValue<string>() == tx)) throw new MockError("S10120", "外部系統交易序號重複");
}

void UseTx(JsonNode b)
{
    if (b["extTransactionNo"]?.GetValue<string>() is string tx) store.UsedTx.Add(tx);
}

string Req(JsonNode b, string key, string code, string desc)
{
    var v = b[key]?.GetValue<string>();
    return string.IsNullOrWhiteSpace(v) ? throw new MockError(code, desc) : v;
}

string Station(JsonNode? n, string code, string desc)
{
    var v = n?.GetValue<string>();
    return v is not null && stationCodes.Contains(v) ? v : throw new MockError(code, desc);
}

int Price(int psgrType) =>
    Cfg()["pricing"]?["byPsgrType"]?[psgrType.ToString()]?.GetValue<int>() ?? Cfg()["pricing"]?["fullPrice"]?.GetValue<int>() ?? 583;

static bool TryTime(JsonNode? n, out DateTime t) =>
    DateTime.TryParseExact(n?.GetValue<string>(), "yyyyMMddHHmmss", null, System.Globalization.DateTimeStyles.None, out t);

static string Fmt(DateTime d) => d.ToString("yyyyMMddHHmmss");
static string TktNo() => "N6" + Code(13).ToUpperInvariant();
static string Code(int n) => string.Concat(Enumerable.Range(0, n).Select(_ => "ABCDEFGHJKLMNPQRSTUVWXYZ0123456789"[RandomNumberGenerator.GetInt32(34)]));
static string Trunc(string s, int n) => s.Length > n ? s[..n] + " …" : s;
static void Log(string code, string path, string msg) => Console.WriteLine($"[{DateTime.Now:HH:mm:ss}] {code} {path} {msg}");

static JsonObject Header(string msgCode, string msgDesc, byte[] iv) => new()
{
    ["systemDateTime"] = DateTime.Now.ToString("yyyyMMddHHmmss"),
    ["msgCode"] = msgCode,
    ["msgDesc"] = msgDesc,
    ["iv"] = Convert.ToBase64String(iv),
};

IResult Json(JsonObject o) => Results.Text(o.ToJsonString(jsonOut), "application/json", Encoding.UTF8);

// 實際台鐵回傳的布林值為字串（主程式有 Replace("\"true\"", "true") 處理），mock 比照
static void BoolToString(JsonNode? n)
{
    switch (n)
    {
        case JsonObject o:
            foreach (var k in o.Select(p => p.Key).ToList())
            {
                if (o[k] is JsonValue v && v.TryGetValue<bool>(out var bv)) o[k] = bv ? "true" : "false";
                else BoolToString(o[k]);
            }
            break;
        case JsonArray a:
            foreach (var x in a) BoolToString(x);
            break;
    }
}

JsonNode LoadScenarios()
{
    var stamp = File.GetLastWriteTimeUtc(scenarioPath);
    if (stamp != scenarioStamp) { scenarioCounters.Clear(); scenarioStamp = stamp; }
    try { return JsonNode.Parse(File.ReadAllText(scenarioPath)) ?? new JsonObject(); }
    catch (Exception ex) { Console.WriteLine($"⚠ scenarios.json 解析失敗，以 success 處理：{ex.Message}"); return new JsonObject(); }
}

JsonNode Cfg() => LoadScenarios();

JsonNode? PickScenario(JsonNode scenarios, string code)
{
    var sc = scenarios["apis"]?[code];
    if (sc?["times"]?.GetValue<int>() is int times)
    {
        lock (scenarioCounters)
        {
            scenarioCounters.TryGetValue(code, out var used);
            if (used >= times) return null; // 次數用完 → success
            scenarioCounters[code] = used + 1;
        }
    }
    return sc;
}

// ======================= 型別 =======================

record Result(string Code, string Desc, JsonObject? Body)
{
    public static Result Ok(JsonObject body) => new("000000", "執行成功", body);
    public static Result Err(string code, string desc) => new(code, desc, null);
}

class MockError(string code, string message) : Exception(message)
{
    public string Code { get; } = code;
}

class Store
{
    private readonly string _path;
    private JsonObject _root;

    public Store(string path)
    {
        _path = path;
        _root = File.Exists(path) ? JsonNode.Parse(File.ReadAllText(path))!.AsObject() : NewRoot();
    }

    public JsonObject Orders => _root["orders"]!.AsObject();
    public JsonObject Holidays => _root["holidays"]!.AsObject();
    public JsonObject Videos => _root["videos"]!.AsObject();
    public JsonArray UsedTx => _root["usedTx"]!.AsArray();

    public void Save() => File.WriteAllText(_path, _root.ToJsonString(new JsonSerializerOptions
    {
        WriteIndented = true, Encoder = JavaScriptEncoder.Create(UnicodeRanges.All),
    }));

    public void Reset() { lock (this) { _root = NewRoot(); Save(); } }

    private static JsonObject NewRoot() => new()
    {
        ["orders"] = new JsonObject(), ["holidays"] = new JsonObject(), ["videos"] = new JsonObject(), ["usedTx"] = new JsonArray(),
    };
}
