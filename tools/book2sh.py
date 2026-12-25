#!/usr/bin/env python3
import argparse
import hashlib
import html
import os
import re
import sys
import time
import urllib.parse
import urllib.request

BOOKS = {
    "mlfs": "https://www.linuxfromscratch.org/mlfs/view/stable-m32/",
    "glfs": "https://www.linuxfromscratch.org/glfs/view/stable-systemd/",
    "blfs": "https://www.linuxfromscratch.org/blfs/view/stable-systemd/",
}

TEST_PATTERNS = [
    r"\bmake\b[^\n]*\b(check[-\w]*|test|tests|testsuite|test_harness|installcheck|distcheck)\b",
    r"\bgroupadd\s+.*\bdummy\b",
    r"\bgroupdel\s+dummy\b",
    r"\buseradd\s+.*\btester\b",
    r"\buserdel\s+tester\b",
    r"\bdummy:x:",
    r"\bmake\s+-C\s+\S+\s+(check|test)\b",
    r"\bmake\s+(-[a-zA-Z]\d*\s+)*(\w+=\S+\s+)*(check|check-root|test_harness)\b",
    r"^\s*bash\s+tests/run\.sh",
    r"^\s*groupadd\s+-g\s+102\s+dummy",
    r"^\s*groupdel\s+dummy",
    r"\bninja\s+(-C\s+\S+\s+)?test\b",
    r"\bmeson\s+test\b",
    r"\bctest\b",
    r"\btests/run\.sh\b",
    r"^\s*\./(run_?)?tests?(\.sh)?\b",
    r"\bsu\s+tester\b",
    r"\bchown\s+(-R\s+)?tester\b",
    r"\btest\.log\b",
    r"\bpytest\b",
    r"\btox\b",
    r"\bruntest\b",
    r"\bulimit\s+-s\s+-H\b",
]

DOC_PATTERNS = [
    r"\bdoxygen\b",
    r"^\s*make\s+docs?\s*$",
    r"\bdoc/api-1\.0\b",
    r"\bDocumentation/\*",
    r"\bdoc/\*\.txt\b",
]


DROP_LINES = [
    r"^\s*exec\s+/usr/bin/bash\s+--login\s*$",
    r"^\s*exec\s+/bin/bash\s+--login\s*$",
    r"^\s*grep\s+\"Timed out\"",
    r"^\s*systemctl\s+(disable|enable|start|stop|daemon-reload)",
    r"^\s*grep\s+(-[a-zA-Z]+\s+)*['\"]?\^?FAIL",
    r"^\s*tzselect\s*$",
    r"^\s*bash\s+-e\s*$",
    r"^\s*exit\s*$",
    r"^\s*ABI=32 \./configure \.\.\.\s*$",
    r"^\s*awk .*gmp-check-log",
    r"^\s*passwd\s+",
    r"^\s*mv\s+-v\s+/usr/share/doc/",
    r"^\s*exit\s*$",
]


def cache_dir():
    d = os.environ.get("LIGHTY_CACHE", os.path.join(os.path.expanduser("~"), ".cache", "lightyos"))
    p = os.path.join(d, "html")
    os.makedirs(p, exist_ok=True)
    return p


def fetch(url):
    key = hashlib.sha1(url.encode()).hexdigest()
    path = os.path.join(cache_dir(), key)
    if os.path.exists(path):
        with open(path, "rb") as f:
            return f.read().decode("utf-8", "replace")
    last = None
    for attempt in range(4):
        try:
            with urllib.request.urlopen(url, timeout=60) as r:
                data = r.read()
            with open(path, "wb") as f:
                f.write(data)
            return data.decode("utf-8", "replace")
        except Exception as e:
            last = e
            time.sleep(2 * (attempt + 1))
    raise SystemExit("cannot fetch %s: %s" % (url, last))


def page_url(ref):
    book, path = ref.split(":", 1)
    return urllib.parse.urljoin(BOOKS[book], path)


def ref_from_url(url):
    url = url.split("#")[0]
    for book, base in BOOKS.items():
        if url.startswith(base):
            return "%s:%s" % (book, url[len(base):])
    return None


def strip_tags(s):
    return html.unescape(re.sub(r"<[^>]+>", "", s))


def title_of(t):
    m = re.search(r'<h1 class="sect1">(.*?)</h1>', t, re.S)
    if not m:
        return ""
    return re.sub(r"^\d+(\.\d+)*\.?\s*", "", re.sub(r"\s+", " ", strip_tags(m.group(1))).strip())


def name_version(title):
    title = re.sub(r"\s+", "-", title.split(" - ")[0]).strip() if " from " in title else title
    m = re.match(r"^([A-Za-z0-9_.+:]+(?:-[A-Za-z_+][A-Za-z0-9_.+:]*)*)-([0-9][^\s]*)", title)
    if m:
        return m.group(1), m.group(2)
    return re.sub(r"\s+", "-", title.split(" - ")[0]).strip(), ""


def sections(t):
    parts = re.split(r'(?=<h2 class="sect2">)', t)
    out = []
    for p in parts[1:]:
        m = re.match(r'<h2 class="sect2">(.*?)</h2>', p, re.S)
        head = re.sub(r"\s+", " ", strip_tags(m.group(1))).strip() if m else ""
        out.append((head, p))
    return out


def install_blocks(t):
    secs = sections(t)
    chosen = [p for h, p in secs if re.search(r"install|32-bit|^[0-9.]+ *building|configuring glibc|^downloading (xorg|vulkan)", h, re.I) and not re.search(r"depend|explanation|content", h, re.I)]
    if not chosen:
        body = t
        cut = re.search(r'<h2 class="sect2">\s*(Command Explanations|Contents|Configuration)', body)
        if cut:
            body = body[: cut.start()]
        chosen = [body]
    blocks = []
    for sec in chosen:
        for m in re.finditer(r'<pre class="(userinput|root)"[^>]*>(.*?)</pre>', sec, re.S):
            raw = m.group(2)
            if "replaceable" in raw:
                continue
            text = strip_tags(raw).strip("\n")
            if re.search(r"(^|\s)<[A-Za-z]", text) and "<<" not in text and "< " not in text:
                continue
            blocks.append(text)
    return blocks


def is_test_block(b):
    return any(re.search(p, b) for p in TEST_PATTERNS)


def is_doc_block(b):
    return any(re.search(p, b, re.M) for p in DOC_PATTERNS)


def clean_block(b):
    b = re.sub(r"grep -v '\^#' (\S+) \| wget -i- -c \\\s*\n\s*-B \S+", lambda m: "grep -v '^#' %s | while read -r f; do cp \"$LIGHTY_SRC/$(basename \"$f\")\" .; done" % m.group(1), b)
    lines = []
    for ln in b.split("\n"):
        if any(re.match(p, ln) for p in DROP_LINES):
            continue
        lines.append(ln)
    return "\n".join(lines)


def unchain(b):
    return re.sub(r"[ \t]*&&[ \t]*$", "", b, flags=re.M)


def downloads(t):
    urls = []
    md5 = None
    for m in re.finditer(r"<li[^>]*>(.*?)</li>", t, re.S):
        item = m.group(1)
        txt = re.sub(r"\s+", " ", strip_tags(item)).strip()
        if re.search(r"Download MD5 sum", txt):
            mm = re.search(r"([0-9a-f]{32})", txt)
            if mm:
                md5 = mm.group(1)
        if re.search(r"Download( \((HTTP|FTP)\))?:|Required patch|Additional download", txt):
            for a in re.finditer(r'href=\s*"(https?://[^"]+)"', item):
                if not a.group(1).endswith("/"):
                    urls.append((a.group(1), txt))
    main = None
    extra = []
    for u, txt in urls:
        if re.search(r"^Download( \((HTTP|FTP)\))?:", txt) and main is None:
            main = u
        elif u not in extra and u != main:
            extra.append(u)
    return main, md5, extra


def dependencies(t, page_url_, kinds):
    m = re.search(r"<h3>\s*[^<]*Dependencies\s*</h3>(.*?)(?=<h2 class=\"sect2\">)", t, re.S)
    if not m:
        return []
    out = []
    groups = []
    for d in re.finditer(r"<details[^>]*>\s*<summary>\s*(\w+)\s*</summary>(.*?)</details>", m.group(1), re.S):
        groups.append((d.group(1).lower(), d.group(2)))
    for d in re.finditer(r'<p class="(required|recommended|optional)"[^>]*>(.*?)</p>', m.group(1), re.S):
        groups.append((d.group(1).lower(), d.group(2)))
    for kind, body in groups:
        if kind not in kinds:
            continue
        for a in re.finditer(r'<a\s+class=\s*"xref"\s+href=\s*"([^"]+)"', body):
            u = urllib.parse.urljoin(page_url_, a.group(1))
            r = ref_from_url(u)
            if r and r.endswith(".html"):
                out.append(r)
    return out


def load_list(path):
    if not path or not os.path.exists(path):
        return []
    with open(path, encoding="utf-8") as f:
        return [ln.strip() for ln in f if ln.strip()]


def skipped(ref, skips):
    return any(s in ref for s in skips)


def key_of(ref):
    return os.path.basename(ref.split(":", 1)[1]).replace(".html", "").lower()


def requires(ref, key):
    url = page_url(ref)
    return any(key_of(d) == key for d in dependencies(fetch(url), url, {"required"}))


def resolve(roots, kinds, skips, done):
    order = []
    seen = set(key_of(d) for d in done)

    def visit(ref):
        k = key_of(ref)
        if k in seen or skipped(ref, skips):
            return
        seen.add(k)
        t = fetch(page_url(ref))
        later = []
        required = dependencies(t, page_url(ref), kinds & {"required"})
        for d in required:
            visit(d)
        for d in dependencies(t, page_url(ref), kinds - {"required"}):
            if requires(d, k):
                later.append(d)
            else:
                visit(d)
        if install_blocks(t):
            order.append(ref)
        for d in later:
            visit(d)

    for r in roots:
        visit(r)
    return order


def lfs_sources(path):
    out = {}
    for ln in load_list(path):
        out[os.path.basename(ln.split()[0]).lower()] = ln.split()[0]
    return out


def find_lfs_source(name, version, sources):
    name = {"Libelf-from-Elfutils": "elfutils", "D-Bus": "dbus"}.get(name, name)
    pref = ("%s-%s." % (name.replace("::", "-"), version)).lower()
    for k, v in sources.items():
        if k.replace("_", "-").startswith(pref):
            return v
    low = name.lower()
    for k, v in sources.items():
        if k.replace("_", "-").startswith(low + "-") and ("-%s." % version) in k and "-doc-" not in k:
            return v
    return None


def source_for(ref, t, sources):
    title = title_of(t)
    name, version = name_version(title)
    main, md5, extra = downloads(t)
    script = "\n".join(install_blocks(t))
    for u in re.findall(r'href=\s*"(https?://[^"]+\.(?:patch(?:\.gz)?|tar\.[a-z0-9]+|tgz))"', t):
        if u != main and u not in extra and os.path.basename(u) in script:
            extra.append(u)
    if main:
        return name, version, main, md5, extra
    url = find_lfs_source(name, version, sources) if sources else None
    return name, version, url, None, extra


def gen_script(ref, wget_list, subst_dir):
    t = fetch(page_url(ref))
    sources = lfs_sources(wget_list)
    name, version, url, md5, extra = source_for(ref, t, sources)
    blocks = [clean_block(b) for b in install_blocks(t) if not is_test_block(b) and not is_doc_block(b)]
    if ref.startswith(("glfs:", "blfs:")):
        blocks = [unchain(b) for b in blocks]
    slug = ref.replace(":", "-").replace("/", "-").replace(".html", "")
    lines = ["#!/usr/bin/env bash", 'set -eo pipefail', '. "${LIGHTY_ENV:-/lighty/env.sh}"']
    lines.append('lighty_begin "%s" "%s"' % (name, version))
    lines.append('cd "$LIGHTY_SRC"')
    top = None
    if url:
        tarball = os.path.basename(urllib.parse.urlparse(url).path)
        if re.search(r"\.(tar\.(gz|xz|bz2|zst|lz)|tgz|tbz2|txz)$", tarball):
            lines.append('tarball="$LIGHTY_SRC/%s"' % tarball)
            lines.append('top=$(tar -tf "$tarball" 2>/dev/null | sed -n \'1{s,/.*,,;p}\') || true')
            lines.append('[ -n "$top" ] || { echo "cannot read $tarball" >&2; exit 1; }')
            lines.append('rm -rf "$LIGHTY_SRC/$top"')
            lines.append('tar -xf "$tarball"')
            lines.append('cd "$LIGHTY_SRC/$top"')
            top = True
    if not top:
        lines.append('rm -rf "$LIGHTY_SRC/work-%s"; mkdir -p "$LIGHTY_SRC/work-%s"; cd "$LIGHTY_SRC/work-%s"' % (slug, slug, slug))
    lines.append("")
    for b in blocks:
        lines.append(b)
        lines.append("")
    lines.append('cd "$LIGHTY_SRC"')
    if top:
        lines.append('rm -rf "$LIGHTY_SRC/$top"')
    else:
        lines.append('rm -rf "$LIGHTY_SRC/work-%s"' % slug)
    lines.append('lighty_end')
    text = "\n".join(lines) + "\n"
    sub = os.path.join(subst_dir, slug + ".sed") if subst_dir else None
    return text, sub, name, version


def cmd_resolve(a):
    kinds = set(a.kinds.split(","))
    skips = load_list(a.skip)
    done = set(load_list(a.done))
    for r in resolve(a.pages, kinds, skips, done):
        print(r)


def cmd_gen(a):
    text, sub, name, version = gen_script(a.page, a.wget_list, a.subst_dir)
    if sub and os.path.exists(sub):
        import subprocess
        text = subprocess.run(["sed", "-E", "-f", sub], input=text, capture_output=True, text=True, check=True).stdout
    with open(a.out, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
    os.chmod(a.out, 0o755)
    print("%s %s" % (name, version))


def cmd_sources(a):
    sources = lfs_sources(a.wget_list)
    seen = set()
    for ref in a.pages:
        t = fetch(page_url(ref))
        name, version, url, md5, extra = source_for(ref, t, sources)
        if url and url not in seen:
            seen.add(url)
            print("%s\t%s" % (url, md5 or "-"))
        for e in extra:
            if e not in seen:
                seen.add(e)
                print("%s\t-" % e)


def cmd_list(a):
    t = fetch(page_url(a.page))
    m = re.search(r'<pre class="userinput"[^>]*>(.*?)</pre>', t, re.S)
    b = re.search(r"-B\s+(https?://\S+)", strip_tags(t))
    base = b.group(1) if b else ""
    for ln in strip_tags(m.group(1)).split(chr(10)):
        ln = ln.strip()
        if re.search(r"\.(tar\.[a-z0-9]+|tgz)$", ln) and not ln.startswith("#"):
            print(base + ln)


def cmd_check(a):
    bad = 0
    for ref in a.pages:
        try:
            t = fetch(page_url(ref))
        except SystemExit as e:
            print("MISSING %s" % ref)
            bad = 1
            continue
        n = len([b for b in install_blocks(t) if not is_test_block(b) and not is_doc_block(b)])
        print("%-40s %3d blocks  %s" % (ref, n, title_of(t)))
    sys.exit(bad)


def main():
    p = argparse.ArgumentParser()
    sp = p.add_subparsers(dest="cmd", required=True)
    r = sp.add_parser("resolve")
    r.add_argument("--kinds", default="required,recommended")
    r.add_argument("--skip")
    r.add_argument("--done")
    r.add_argument("pages", nargs="+")
    r.set_defaults(fn=cmd_resolve)
    g = sp.add_parser("gen")
    g.add_argument("--wget-list")
    g.add_argument("--subst-dir")
    g.add_argument("page")
    g.add_argument("out")
    g.set_defaults(fn=cmd_gen)
    s = sp.add_parser("sources")
    s.add_argument("--wget-list")
    s.add_argument("pages", nargs="+")
    s.set_defaults(fn=cmd_sources)
    x = sp.add_parser("list")
    x.add_argument("page")
    x.set_defaults(fn=cmd_list)
    c = sp.add_parser("check")
    c.add_argument("pages", nargs="+")
    c.set_defaults(fn=cmd_check)
    a = p.parse_args()
    a.fn(a)


if __name__ == "__main__":
    main()
