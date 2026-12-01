#!/usr/bin/env python3
from pathlib import Path
from urllib.parse import quote

root = Path(__file__).resolve().parent.parent
docs = root / "docs"
notes = docs / "notes"


# 1. 목차(_sidebar.md) 갱신
def title_of(f):
    for line in f.read_text(encoding="utf-8").splitlines():
        if line.startswith("# "):
            return line[2:].strip()
    return f.stem

# 정렬: 트러블슈팅(고정) → 알파벳으로 시작하는 노트 → 숫자로 시작하는 노트
# notes/ 바로 아래의 .md 만 대상 (하위 폴더 제외)
TROUBLE = "troubleshooting.md"

def sort_key(f):
    group = 1 if f.name[0].isdigit() else 0
    return (group, f.name.lower())

others = sorted(
    (f for f in notes.glob("*.md") if f.is_file() and f.name != TROUBLE),
    key=sort_key,
)

lines = [f"- [🔧 트러블슈팅](/notes/{TROUBLE})", ""]
for f in others:
    lines.append(f"- [{title_of(f)}](/notes/{quote(f.name)})")

(docs / "_sidebar.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
print("목차 갱신 완료")


# 2. README.md → docs/index.md (사이트 첫 화면)
#    README 링크의 "docs/" 를 떼서 사이트 기준 경로로 바꿈
readme = (root / "README.md").read_text(encoding="utf-8")
readme = readme.replace("](docs/", "](").replace("](./docs/", "](")

(docs / "index.md").write_text(
    "<!-- README.md 에서 자동 생성 (make sidebar). 직접 수정 X -->\n\n" + readme,
    encoding="utf-8",
)
print("첫 화면 갱신 완료 (README.md → docs/index.md)")
