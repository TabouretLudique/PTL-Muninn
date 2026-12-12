"""Writes appcast.xml, the feed Sparkle reads to find a newer PTL Muninn (decision 47).

app/publish.sh runs it for each release and sends the file next to PTL-Muninn.dmg. The feed
holds one item, the release it is sent with: GitHub serves the file of the newest public
release, so the newest version is the only one an app is offered.

    python3 packaging/appcast.py --version 0.2.0 --build 123 \\
        --url https://github.com/<owner>/<repository>/releases/download/v0.2.0/PTL-Muninn.dmg \\
        --signature <EdDSA signature> --length <bytes> --changelog ../CHANGELOG.md --out appcast.xml

The words people read in the update window are the section of CHANGELOG.md whose heading
starts with the version ("## 0.2.0 (2027-01-15)"). A release without its section stops here:
name the "Since ..." section after the version first.

Only the Python standard library.
"""

import argparse
import html
import re
import sys
from email.utils import formatdate
from xml.sax.saxutils import escape, quoteattr

SPARKLE = "http://www.andymatuschak.org/xml-namespaces/sparkle"
# The oldest macOS the app opens on, as in LSMinimumSystemVersion (app/build.sh). Sparkle
# 2.10 wants it in every item of a feed written by hand.
MINIMUM_MACOS = "14.0"


def section(changelog: str, version: str) -> str:
    """The lines under the heading of this version, up to the next heading."""
    out, inside = [], False
    for line in changelog.splitlines():
        if line.startswith("## "):
            if inside:
                break
            inside = re.match(r"## " + re.escape(version) + r"\b", line) is not None
            continue
        if inside:
            out.append(line)
    return "\n".join(out).strip()


def inline(text: str) -> str:
    text = html.escape(text, quote=False)
    text = re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", text)
    text = re.sub(r"`(.+?)`", r"<code>\1</code>", text)
    return text


def to_html(notes: str) -> str:
    """The little Markdown of CHANGELOG.md: paragraphs and lists of points."""
    blocks, items, para = [], [], []

    def close_para():
        if para:
            blocks.append("<p>" + inline(" ".join(para)) + "</p>")
            para.clear()

    def close_list():
        if items:
            blocks.append("<ul>" + "".join(f"<li>{inline(i)}</li>" for i in items) + "</ul>")
            items.clear()

    for raw in notes.splitlines():
        line = raw.strip()
        if not line:
            close_para()
            continue
        if line.startswith("- "):
            close_para()
            items.append(line[2:])
        elif items and raw.startswith("  "):
            items[-1] += " " + line
        else:
            close_list()
            para.append(line)
    close_para()
    close_list()
    return "\n".join(blocks)


def appcast(version, build, url, signature, length, notes_html, link):
    item = f"""    <item>
      <title>PTL Muninn {escape(version)}</title>
      <pubDate>{formatdate(usegmt=True)}</pubDate>
      <sparkle:version>{escape(str(build))}</sparkle:version>
      <sparkle:shortVersionString>{escape(version)}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>{MINIMUM_MACOS}</sparkle:minimumSystemVersion>
      <description><![CDATA[{notes_html}]]></description>
      <enclosure url={quoteattr(url)} length="{int(length)}" type="application/octet-stream"
                 sparkle:edSignature={quoteattr(signature)}/>
    </item>"""
    return f"""<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="{SPARKLE}">
  <channel>
    <title>PTL Muninn</title>
    <link>{escape(link)}</link>
    <description>Updates of PTL Muninn</description>
    <language>en</language>
{item}
  </channel>
</rss>
"""


def main(argv=None):
    ask = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ask.add_argument("--version", required=True)
    ask.add_argument("--build", required=True, type=int, help="CFBundleVersion of the app")
    ask.add_argument("--url", required=True, help="where the disk image is downloaded")
    ask.add_argument("--signature", required=True, help="sparkle:edSignature from sign_update")
    ask.add_argument("--length", required=True, type=int, help="size of the disk image in bytes")
    ask.add_argument("--changelog", required=True)
    ask.add_argument("--link", default="https://github.com/commandantp/PTL-Muninn")
    ask.add_argument("--out", required=True)
    a = ask.parse_args(argv)

    with open(a.changelog, encoding="utf-8") as f:
        notes = section(f.read(), a.version)
    if not notes:
        sys.exit(f'CHANGELOG.md has no section "## {a.version} ...". Name the newest section '
                 "after this version, then publish.")
    if "]]>" in notes:
        sys.exit("CHANGELOG.md holds ]]>, which the feed cannot carry.")
    if not a.url.startswith("https://"):
        sys.exit("The disk image must be downloaded over https.")
    with open(a.out, "w", encoding="utf-8") as f:
        f.write(appcast(a.version, a.build, a.url, a.signature, a.length, to_html(notes), a.link))
    print(f"  feed written: PTL Muninn {a.version}, build {a.build}")


if __name__ == "__main__":
    main()
