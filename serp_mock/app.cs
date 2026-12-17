#:sdk Microsoft.NET.Sdk.Web
#:property PublishAot=false

// SERP SSO 驗證假服務（僅供本機離線開發）
// 模擬 https://userp.liontravel.com/Home/SSOLoginAuthorizationResult
// 回應格式對應 CENTCTRLAPI 的 SerpAuthenticatOutputModel：
//   { "IsAuthorized": "Y", "Data": { "UserNM", "UserEMail", "UserUnitID", "UserTeamID" } }
//
// 啟動：dotnet run app.cs        （預設 http://127.0.0.1:6705）
// 使用者資料：users.json（每次請求重新讀取，改完不用重啟）

using System.Text.Json.Nodes;

var builder = WebApplication.CreateBuilder(args);
builder.Services.ConfigureHttpJsonOptions(o => o.SerializerOptions.PropertyNamingPolicy = null);
var app = builder.Build();

var usersPath = Path.Combine(AppContext.GetData("EntryPointFileDirectoryPath") as string ?? Directory.GetCurrentDirectory(), "users.json");
var url = Environment.GetEnvironmentVariable("SERP_MOCK_URL") ?? "http://127.0.0.1:6705";

app.MapGet("/Home/SSOLoginAuthorizationResult", (string? userID, string? systemID, string? sessionID) =>
{
    var config = JsonNode.Parse(File.ReadAllText(usersPath))!;
    var rejectSessionIds = config["rejectSessionIds"]?.AsArray().Select(x => x!.GetValue<string>()).ToHashSet() ?? [];

    // 模擬驗證失敗：未帶 UserID／SessionID，或 SessionID 在拒絕清單中
    if (string.IsNullOrWhiteSpace(userID) || string.IsNullOrWhiteSpace(sessionID) || rejectSessionIds.Contains(sessionID))
    {
        Console.WriteLine($"[SERP mock] REJECT userID={userID} systemID={systemID} sessionID={sessionID}");
        return Results.Json(new { IsAuthorized = "N", Data = (object?)null });
    }

    var user = config["users"]?[userID] ?? config["default"]!;
    var data = new
    {
        UserNM = user["UserNM"]?.GetValue<string>() ?? $"測試使用者{userID}",
        UserEMail = user["UserEMail"]?.GetValue<string>() ?? $"{userID}@example.test",
        UserUnitID = user["UserUnitID"]?.GetValue<string>() ?? "",
        UserTeamID = user["UserTeamID"]?.GetValue<string>() ?? ""
    };

    Console.WriteLine($"[SERP mock] OK userID={userID} systemID={systemID} sessionID={sessionID} → {data.UserNM} / {data.UserEMail} / {data.UserUnitID} / {data.UserTeamID}");
    return Results.Json(new { IsAuthorized = "Y", Data = data });
});

app.MapGet("/", () => Results.Text("SERP mock is running. GET /Home/SSOLoginAuthorizationResult?UserID=&SystemID=&SessionID="));

app.Run(url);
