# 把各种极端打法的战役输出并成一张表。
# 用法：python tests/tools/style_report.py <目录>   （目录里是 st_<打法>.txt，每个都是 test_campaign.gd --style=<打法> 的输出）
import glob, json, os, sys

COLS = [("job:steal", "下手"), ("contract", "订单"), ("taken", "委托"), ("case", "结案"), ("resolved", "了结"), ("harmed", "事端害"),
        ("countered", "反查"), ("dumped", "变卖"), ("job:launder", "洗钱"), ("raid", "打赢"), ("lost", "打输"), ("left", "走人"), ("payday", "发薪"), ("made:narcotics", "熬货"), ("evidence", "证据"), ("sealed", "查封")]

rows = []
for path in sorted(glob.glob(os.path.join(sys.argv[1], "st_*.txt"))):
    for line in open(path, encoding="utf-8", errors="replace"):
        if line.startswith("SUMMARY "):
            rows.append(json.loads(line[8:]))

print("| 打法 | 世界 | 结果 | 小时 | 人 | 钱 | " + " | ".join(c[1] for c in COLS) + " |")
print("|" + "---|" * (6 + len(COLS)))
for r in rows:
    s = r["stats"]
    print("| %s | %d | %s | %.1f | %d | %d | %s |" % (r["style"], r["seed"], "通关" if r["ok"] else "停在 " + r["chap"], r["t"] / 3600.0, r["crew"], r["cash"],
          " | ".join(str(int(s.get(c[0], 0))) for c in COLS)))
