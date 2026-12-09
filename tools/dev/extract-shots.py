"""Pulls the small screenshots and screen descriptions out of a walkthrough log.
Usage: python3 extract-shots.py LOG OUT_DIR
"""
import base64, os, re, sys
log, out = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)
stamp = re.compile(r"^\d{4}-\d{2}-\d{2}T[\d:.]+Z ")
name, lines, kind = None, [], None
count = 0
with open(log, encoding="utf-8", errors="replace") as handle:
    for raw in handle:
        line = stamp.sub("", raw.rstrip("\n"))
        begin = re.match(r"-----BEGIN (SCREENSHOT|SCREEN DESCRIPTION) (.+)-----$", line)
        if begin:
            kind, name, lines = begin.group(1), begin.group(2), []
            continue
        if line.startswith("-----END SCREEN"):
            if name:
                path = os.path.join(out, name)
                if kind == "SCREENSHOT":
                    with open(path, "wb") as target:
                        target.write(base64.b64decode("".join(lines)))
                else:
                    with open(path, "w", encoding="utf-8") as target:
                        target.write("\n".join(lines))
                count += 1
            name = None
            continue
        if name:
            lines.append(line)
print(count, "files written to", out)
