#:package LionTech.Utility@1.24.3.2
#:property PublishAot=false

// 用 LionTech.Utility 加密連線字串（與主程式 DbConnectionFactory 的 Security.Decrypt 成對）
// 用法：echo "<明文連線字串>" | dotnet run tools/conn_encrypt/encrypt.cs
// 輸出加密字串，並自我驗證可解回原文。
// ⚠ Security.Encrypt 為依 Security.Decrypt 推測的 API 名稱，套件到手後若編譯失敗需依實際 API 調整。

using LionTech.Utility;

var plain = Console.In.ReadToEnd().Trim();
if (string.IsNullOrEmpty(plain))
{
    Console.Error.WriteLine("請由 stdin 傳入明文連線字串");
    return 2;
}

var encrypted = Security.Encrypt(plain);
if (Security.Decrypt(encrypted) != plain)
{
    Console.Error.WriteLine("✗ 加密後無法解回原文");
    return 1;
}

Console.WriteLine(encrypted);
return 0;
