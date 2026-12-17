"""整理 test-audit.sh 產生的測試結果（TRX）與涵蓋率（Cobertura），只看新程式 Centctrl.Api。

用法：python3 tools/test_audit_report.py results.trx coverage.cobertura.xml
"""
import collections
import sys
import xml.etree.ElementTree as ET

PACKAGE = "Centctrl.Api"
TRX_NS = {"t": "http://microsoft.com/schemas/VisualStudio/TeamTest/2010"}


def tests(trx_path):
    root = ET.parse(trx_path).getroot()
    results = root.findall(".//t:UnitTestResult", TRX_NS)
    outcomes = collections.Counter(r.get("outcome") for r in results)
    by_class = collections.Counter()
    failed = []
    for r in results:
        name = r.get("testName")
        cls = name.split("(")[0].rsplit(".", 1)[0].replace("Centctrl.Api.Tests.", "")
        by_class[cls] += 1
        if r.get("outcome") != "Passed":
            failed.append(f"{r.get('outcome')}  {name}")

    print("== 測試結果")
    print(f"總計 {len(results)}：" + "、".join(f"{k} {v}" for k, v in sorted(outcomes.items())))
    for name in failed:
        print("  " + name)
    print()
    print("== 各測試類別的測試數")
    for cls, n in sorted(by_class.items()):
        print(f"{n:5}  {cls}")
    print()


def source_line(path, number, cache={}):
    if path not in cache:
        try:
            with open(path, encoding="utf-8-sig") as f:
                cache[path] = f.read().splitlines()
        except OSError:
            cache[path] = []
    lines = cache[path]
    return lines[number - 1].strip() if 0 < number <= len(lines) else ""


def coverage(cobertura_path):
    root = ET.parse(cobertura_path).getroot()
    files = collections.defaultdict(lambda: {"hits": {}, "branches": {}})
    for pkg in root.iter("package"):
        if pkg.get("name") != PACKAGE:
            continue
        for cls in pkg.iter("class"):
            path = cls.get("filename")
            for line in cls.iter("line"):
                n, hits = int(line.get("number")), int(line.get("hits"))
                d = files[path]
                d["hits"][n] = max(d["hits"].get(n, 0), hits)
                if line.get("branch") == "True":
                    d["branches"][n] = line.get("condition-coverage", "")

    if not files:
        print(f"== 涵蓋率：找不到 {PACKAGE} 的資料")
        return

    total = covered = 0
    detail = []
    print(f"== 涵蓋率（{PACKAGE}）：執行到的行數／可執行行數")
    for path, d in sorted(files.items()):
        hits = d["hits"]
        n_cov = sum(1 for h in hits.values() if h > 0)
        total += len(hits)
        covered += n_cov
        short = path.split(PACKAGE + "/", 1)[-1]
        print(f"{n_cov:4}/{len(hits):<4} {short}")
        missed = sorted(n for n, h in hits.items() if h == 0)
        partial = sorted((n, c) for n, c in d["branches"].items() if not c.startswith("100"))
        if missed or partial:
            detail.append((short, path, missed, partial))
    print(f"合計 {covered}/{total}（{covered / total * 100:.1f}%）")
    print()

    print("== 沒執行到的行與沒走完的分支")
    if not detail:
        print("無")
    for short, path, missed, partial in detail:
        print(f"-- {short}")
        for n in missed:
            print(f"  未執行 {n:4}: {source_line(path, n)}")
        for n, c in partial:
            print(f"  分支 {c.split(' ')[-1]:>7} {n:4}: {source_line(path, n)}")


if __name__ == "__main__":
    tests(sys.argv[1])
    coverage(sys.argv[2])
