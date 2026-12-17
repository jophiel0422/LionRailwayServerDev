---
description: 開關本機假服務 serp_mock／trh_mock（up：未啟動時啟動／down：關閉／status：狀態／logs：最近 log；可加 serp 或 trh 只操作其一）
argument-hint: "[up|down|status|logs] [all|serp|trh]"
allowed-tools: Bash(./tools/mock.sh:*)
---

執行結果：

!`./tools/mock.sh $ARGUMENTS 2>&1`

用一兩句繁體中文回報上面的結果（各服務是否執行、網址或錯誤原因；logs 則摘要重點）。若是在進行中的工作裡執行，回報後繼續原本的工作，不要停下。
