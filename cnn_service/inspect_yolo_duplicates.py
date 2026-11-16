from pathlib import Path
from collections import defaultdict
import hashlib
import csv

manifest = Path("yolo_prepared_v1/manifest.csv")
groups = defaultdict(list)

with open(manifest, newline="", encoding="utf-8") as f:
    for row in csv.DictReader(f):
        path = Path(row["prepared_file"])
        if not path.exists():
            continue

        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        groups[digest].append({
            "category": row["category"],
            "source": row["source"],
            "prepared": str(path)
        })

duplicates = [items for items in groups.values() if len(items) > 1]

print("===== EXACT DUPLICATE GROUPS =====")
print("Number of groups:", len(duplicates))

for index, group in enumerate(duplicates, 1):
    print(f"\nGROUP {index} ({len(group)} files)")
    for item in group:
        print("Source:", item["source"])
        print("Prepared:", item["prepared"])

print("\n===== MPO BATCH GROUPS =====")
for batch in ["batch01", "batch02"]:
    files = [
        row["source"]
        for row in csv.DictReader(open(manifest, newline="", encoding="utf-8"))
        if batch in row["source"]
    ]
    print(batch, ":", len(files), "images")
