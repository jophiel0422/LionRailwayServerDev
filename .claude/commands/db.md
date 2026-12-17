---
description: 開關本機 SQL Server（up：未開啟時開啟／down：關閉並釋放記憶體／status：狀態）
argument-hint: "[up|down|status]"
allowed-tools: Bash(./db/db.sh:*)
---

執行結果：

!`./db/db.sh $ARGUMENTS 2>&1`

用一兩句繁體中文回報上面的結果（DB 是否開啟、連線位址或錯誤原因）。若是在進行中的工作裡開啟 DB，回報後繼續原本的工作，不要停下。
