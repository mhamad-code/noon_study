#!/usr/bin/env python3
"""NOON: بيحوّل كتب PDF بمجلد .agent/pdf لفهرس JSON بمجلد .agent/index

لكل كتاب بيطلّع:
  - نص كل صفحة بالـ OCR العربي (النص المدمج بالـ PDF مكسور بهالكتب)
  - المعادلات والرموز من النص المدمج (بتنحفظ أحسن من الـ OCR)
  - فهرس الوحدات من عناوين أعلى الصفحات
  - عناوين فرعية تقريبية
الكتاب اللي ما تغيّر (نفس sha256) بيتخطّى ولا بيعاد فهرسته.
"""
import collections
import concurrent.futures as cf
import datetime
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
import unicodedata
from pathlib import Path

PDF_DIR = Path(".agent/pdf")
OUT_DIR = Path(".agent/index")
DPI = int(os.environ.get("NOON_DPI", "300"))
PAGE_SPEC = os.environ.get("NOON_PAGES", "").strip()  # للاختبار: "1-8,47-52"
INDEX_VERSION = 1

SLUGS = {
    "رياضيات": "math",
    "فيزياء": "physics",
    "كيمياء": "chemistry",
    "علوم": "science",
    "عربي": "arabic",
    "لغة عربية": "arabic",
    "انكليزي": "english",
    "إنكليزي": "english",
    "فرنسي": "french",
    "ديانة": "religion",
}

BIDI = re.compile("[\u200e\u200f\u061c\u202a-\u202e\u2066-\u2069\ufeff]")
AR = re.compile("[\u0600-\u06ff\u0750-\u077f\u08a0-\u08ff\ufb50-\ufdff\ufe70-\ufeff]")
AR_DIGITS = str.maketrans("٠١٢٣٤٥٦٧٨٩", "0123456789")


def log(*a):
    print(*a, flush=True)


def run(cmd, env=None, timeout=300):
    return subprocess.run(
        cmd, capture_output=True, text=True, env=env, timeout=timeout
    )


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()


def clean_line(s):
    s = unicodedata.normalize("NFKC", s)
    s = BIDI.sub("", s)
    return re.sub(r"\s+", " ", s).strip()


def pdf_info(pdf):
    out = run(["pdfinfo", str(pdf)]).stdout
    pages = int(re.search(r"Pages:\s+(\d+)", out).group(1))
    m = re.search(r"Page size:\s+([\d.]+) x ([\d.]+)", out)
    w, h = (float(m.group(1)), float(m.group(2))) if m else (595.0, 842.0)
    return pages, w, h


def parse_spec(spec, n):
    if not spec:
        return list(range(1, n + 1))
    out = set()
    for part in spec.split(","):
        part = part.strip()
        if not part:
            continue
        if "-" in part:
            a, b = part.split("-", 1)
            out.update(range(int(a), int(b) + 1))
        else:
            out.add(int(part))
    return sorted(p for p in out if 1 <= p <= n)


def embedded_pages(pdf, n):
    out = run(["pdftotext", str(pdf), "-"], timeout=600).stdout
    pages = out.split("\f")[:n]
    while len(pages) < n:
        pages.append("")
    return pages


def ocr_env():
    env = dict(os.environ)
    env["OMP_THREAD_LIMIT"] = "1"
    return env


def ocr_image(png):
    r = run(
        ["tesseract", png, "stdout", "-l", "ara", "--psm", "6"],
        env=ocr_env(),
        timeout=180,
    )
    return r.stdout


def ocr_page(args):
    pdf, p, dpi = args
    with tempfile.TemporaryDirectory() as td:
        base = os.path.join(td, "pg")
        run(["pdftoppm", "-r", str(dpi), "-gray", "-f", str(p), "-l", str(p),
             "-singlefile", "-png", str(pdf), base], timeout=180)
        png = base + ".png"
        if not os.path.exists(png):
            return p, ""
        return p, ocr_image(png)


def ocr_header(args):
    pdf, p, w, h = args
    dpi = 300
    pw = int(w * dpi / 72)
    ph = int(h * dpi / 72 * 0.10)
    with tempfile.TemporaryDirectory() as td:
        base = os.path.join(td, "hd")
        run(["pdftoppm", "-r", str(dpi), "-gray", "-f", str(p), "-l", str(p),
             "-x", "0", "-y", "0", "-W", str(pw), "-H", str(ph),
             "-singlefile", "-png", str(pdf), base], timeout=120)
        png = base + ".png"
        if not os.path.exists(png):
            return ""
        txt = ocr_image(png)
    for ln in txt.split("\n"):
        ln = clean_line(ln)
        if len(ln) >= 4:
            return ln
    return ""


# ---------------- تنظيف نص الـ OCR ----------------
def arabic_ratio(s):
    letters = [c for c in s if c.isalpha()]
    if not letters:
        return 0.0
    return sum(1 for c in letters if AR.match(c)) / len(letters)


def clean_ocr(text):
    lines = []
    for raw in text.split("\n"):
        ln = clean_line(raw)
        if not ln:
            continue
        core = re.sub(r"[\W_]+", "", ln)
        if len(core) < 3:
            continue
        lines.append(ln)
    return lines


def bigrams(line):
    w = re.sub(r"[^\w\s]", " ", line).split()
    return {(w[i], w[i + 1]) for i in range(len(w) - 1)}


def find_boilerplate(pages_lines):
    """أزواج كلمات بتتكرر بأكتر من 25% من الصفحات = رأس/تذييل"""
    cnt = collections.Counter()
    for lines in pages_lines.values():
        seen = set()
        for ln in lines:
            seen |= bigrams(ln)
        cnt.update(seen)
    need = max(3, int(0.25 * max(1, len(pages_lines))))
    return {b for b, c in cnt.items() if c >= need}


def strip_boilerplate(lines, boiler):
    out = []
    for ln in lines:
        bg = bigrams(ln)
        words = ln.split()
        if bg and len(words) <= 14 and sum(1 for b in bg if b in boiler) / len(bg) >= 0.6:
            continue
        out.append(ln)
    return out


# ---------------- المعادلات من النص المدمج ----------------
MATH_SYM = set("=+−-×÷·*/→⇌⇄↔⇐⇒≥≤≠≈∆Δ°%^√∑∫[](){}<>±")


def fix_parens(ln):
    """الـ PDF العربي بيقلب الأقواس: )C(g -> C(g)"""
    depth, stray, out = 0, 0, []
    for c in ln:
        if c == "(":
            depth += 1
        elif c == ")":
            if depth == 0:
                stray += 1
                continue
            depth -= 1
        out.append(c)
    if stray and depth:
        return "".join(out) + ")" * min(stray, depth)
    return ln


def extract_formulas(embedded):
    seen, out = set(), []
    for raw in embedded.split("\n"):
        ln = clean_line(raw)
        if len(ln) < 3:
            continue
        ar = len(AR.findall(ln))
        lat = sum(1 for c in ln if c.isascii() and c.isalpha())
        dig = sum(1 for c in ln if c.isdigit())
        sym = sum(1 for c in ln if c in MATH_SYM)
        useful = lat + dig + sym
        if useful < 3 or lat + sym == 0:
            continue
        if ar > 0.35 * (ar + useful):
            continue
        if re.fullmatch(r"[\d\s.,:;|]+", ln):
            continue
        if ln in seen:
            continue
        ln = fix_parens(ln)
        if ln in seen:
            continue
        seen.add(ln)
        out.append(ln[:140])
        if len(out) >= 60:
            break
    return out


# ---------------- الفهرس ----------------
def clean_title(s):
    s = clean_line(s)
    s = re.sub(r"\s*[|‖]+.*$", "", s)
    s = re.sub(
        r"\s*[-–—]\s*(الثالث|الثاني|الأول|الصف|البكالوريا)\b.*$", "", s
    )
    s = re.sub(r"^\W*(درس|فصل|وحدة)\s+", "", s)
    return s.strip(" -–—:|")


def vote_title(cands):
    """بيختار العنوان الأكتر تكراراً (الـ OCR بيغلط بصفحات وبيصيب بصفحات)"""
    groups = collections.defaultdict(list)
    for t in cands:
        k = re.sub(r"[^\u0600-\u06ff ]", "", t)
        k = re.sub(r"\s+", " ", k).strip()
        if len(k) >= 3:
            groups[k].append(t)
    if not groups:
        return None
    best = max(groups.items(), key=lambda kv: (len(kv[1]), len(kv[0])))
    return best[1][0]


def group_units(embedded):
    """بيجمّع الصفحات المتتالية اللي إلها نفس عنوان الصفحة (من النص المدمج)"""
    keys, firsts = [], []
    for t in embedded:
        first = ""
        for ln in t.split("\n"):
            ln = clean_line(ln)
            if ln:
                first = ln
                break
        firsts.append(first)
        keys.append(re.sub(r"[\d\W_]+", "", first))
    groups = []
    for i, k in enumerate(keys, 1):
        if groups and groups[-1]["key"] == k:
            groups[-1]["to"] = i
        else:
            groups.append({"key": k, "from": i, "to": i, "emb": firsts[i - 1]})
    good = []
    for g in groups:
        if g["to"] - g["from"] + 1 >= 2 and g["key"]:
            good.append(g)
    if not good:
        return []
    # الصفحات المفردة بين وحدتين بتنضم للوحدة اللي قبلها
    for i in range(len(good) - 1):
        good[i]["to"] = good[i + 1]["from"] - 1
    return good


def header_candidates(pdf, groups, w, h, pool):
    """OCR لشريط عنوان الصفحة لـ 3 صفحات من كل وحدة"""
    jobs, owner = [], []
    for gi, g in enumerate(groups):
        a, b = g["from"], g["to"]
        for p in sorted({a, (a + b) // 2, b}):
            jobs.append((pdf, p, w, h))
            owner.append(gi)
    per = collections.defaultdict(list)
    for gi, txt in zip(owner, pool.map(ocr_header, jobs)):
        t = clean_title(txt)
        if len(t) >= 3:
            per[gi].append(t)
    return per


def emb_ok(t):
    """عنوان النص المدمج سليم؟ (بدون رموز غريبة وبدون قلب ال التعريف)"""
    if not re.fullmatch(r"[\u0621-\u064a \-–]+", t):
        return False
    return not re.search(r"(^|\s)[وبلكف]?ا[\u0621-\u064a]ل[\u0621-\u064a]", t)


def final_units(groups, strip_cands, first_lines):
    units = []
    for gi, g in enumerate(groups):
        cands = list(strip_cands.get(gi, []))
        for p in range(g["from"], g["to"] + 1):
            t = clean_title(first_lines.get(p, ""))
            if len(t) >= 3:
                cands.append(t)
        emb = clean_title(g.get("emb", ""))
        if emb and emb_ok(emb):
            title = emb  # النص المدمج سليم: أدق من الـ OCR
        else:
            title = vote_title(cands) or "وحدة %d" % (gi + 1)
        units.append({"title": title, "from": g["from"], "to": g["to"]})
    return units


HEAD_RE = re.compile(
    r"^\s*(?:(\d{1,2})\s*[-–.)]?\s+|(أولا|ثانيا|ثالثا|رابعا|خامسا|أولاً|ثانياً|ثالثاً|رابعاً|خامساً)\s*[-–:]\s*)(.{3,60}?)\s*:?\s*$"
)


def find_topics(page_no, lines):
    out = []
    for ln in lines:
        t = ln.translate(AR_DIGITS).strip()
        if not t.rstrip().endswith(":"):
            continue
        m = HEAD_RE.match(t)
        if not m:
            continue
        title = m.group(3).strip(" :-–")
        toks = title.split()
        while toks and re.search(r"[0-9A-Za-z]", toks[-1]):
            toks.pop()
        title = " ".join(toks)
        if re.search(r"\d", title):
            continue
        words = [w for w in title.split() if len(w) >= 2]
        if len(words) < 2 or len(words) > 7:
            continue
        if arabic_ratio(title) < 0.9:
            continue
        if re.match(r"^(تطبيق|تمرين|مسألة|مثال|ملاحظة|حل|ثم|نعلم|نقول|نشكل)", title):
            continue
        out.append({"title": clean_line(t.strip(" :")), "page": page_no})
    return out


def slug_for(subject, sha):
    return SLUGS.get(subject, "b" + sha[:8])


def build_book(pdf, pool):
    sha = sha256(pdf)
    subject = pdf.stem.strip()
    slug = slug_for(subject, sha)
    out_file = OUT_DIR / (slug + ".json")
    if not PAGE_SPEC and out_file.exists():
        try:
            old = json.loads(out_file.read_text(encoding="utf-8"))
            if old.get("sha") == sha and old.get("v") == INDEX_VERSION:
                log("= %s: لا تغيير، تخطّي" % subject)
                return old, out_file
        except Exception:
            pass

    n, w, h = pdf_info(pdf)
    log("+ %s: %d صفحة" % (subject, n))
    emb = embedded_pages(pdf, n)
    emb = [unicodedata.normalize("NFKC", BIDI.sub("", t)) for t in emb]

    groups = group_units(emb)
    strip_cands = header_candidates(pdf, groups, w, h, pool) if groups else {}
    log("  وحدات:", len(groups))

    todo = parse_spec(PAGE_SPEC, n)
    log("  OCR لـ %d صفحة بدقة %d..." % (len(todo), DPI))
    ocr = {}
    done = 0
    for p, txt in pool.map(ocr_page, [(pdf, p, DPI) for p in todo]):
        ocr[p] = txt
        done += 1
        if done % 10 == 0 or done == len(todo):
            log("   %d/%d" % (done, len(todo)))

    lines = {p: clean_ocr(t) for p, t in ocr.items()}
    first_lines = {p: (ls[0] if ls else "") for p, ls in lines.items()}
    units = final_units(groups, strip_cands, first_lines)
    boiler = find_boilerplate(lines)
    pages, topics = [], []
    for p in todo:
        body = strip_boilerplate(lines[p], boiler)
        if body and re.search(r"(الثالث|الثاني|الأول)\s+الثانوي", body[0]):
            body = body[1:]
        entry = {"n": p, "t": "\n".join(body)}
        f = extract_formulas(emb[p - 1])
        if f:
            entry["f"] = f
        pages.append(entry)
        topics.extend(find_topics(p, body))

    book = {
        "v": INDEX_VERSION,
        "subject": subject,
        "slug": slug,
        "sha": sha,
        "pages_total": n,
        "ocr": "tesseract-ara-best-%ddpi" % DPI,
        "built": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d"),
        "units": units,
        "topics": topics,
        "pages": pages,
    }
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    out_file.write_text(
        json.dumps(book, ensure_ascii=False, separators=(",", ":")), encoding="utf-8"
    )
    log("  كتب %s (%d KB)" % (out_file, out_file.stat().st_size // 1024))
    return book, out_file


def main():
    if not PDF_DIR.exists():
        log("ما في مجلد", PDF_DIR)
        return 0
    pdfs = sorted(PDF_DIR.glob("*.pdf"))
    if not pdfs:
        log("ما في ملفات PDF")
        return 0
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    workers = max(1, os.cpu_count() or 1)
    log("عدد العمليات:", workers)
    manifest = []
    with cf.ProcessPoolExecutor(max_workers=workers) as pool:
        for pdf in pdfs:
            try:
                book, f = build_book(pdf, pool)
            except Exception as e:  # كتاب خربان ما بيوقف الباقي
                log("! فشل %s: %s" % (pdf.name, e))
                continue
            manifest.append({
                "subject": book["subject"],
                "slug": book["slug"],
                "file": f.name,
                "pages": book["pages_total"],
                "units": len(book["units"]),
                "sha": book["sha"],
                "bytes": f.stat().st_size,
                "built": book["built"],
            })
    if not PAGE_SPEC:
        (OUT_DIR / "manifest.json").write_text(
            json.dumps({"v": INDEX_VERSION, "books": manifest},
                       ensure_ascii=False, indent=1),
            encoding="utf-8",
        )
        # احذف فهارس كتب انحذفت من .agent/pdf
        keep = {m["file"] for m in manifest} | {"manifest.json"}
        for f in OUT_DIR.glob("*.json"):
            if f.name not in keep:
                f.unlink()
                log("- حذف فهرس قديم", f.name)
    return 0


if __name__ == "__main__":
    sys.exit(main())
