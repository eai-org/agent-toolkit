#!/usr/bin/env python3
# Local copies of the articles of the publication whose feed config.json names, for a quality
# sweep (QUALITY-SWEEP.md).
# Usage: python3 -I articles.py sync [--folder <dir>] [--docs <file>...]
#        python3 -I articles.py selfcheck
# sync reads the feed that config.json beside this script names as articles_feed: Medium answers
# 403 to a direct fetch of an article, but the feed holds the newest articles in full. For each
# feed item that no file in test/quality-sweep/runs/articles/ of the main checkout names in its
# `- URL:` line, it writes <publication date>-<slug>.md there and prints ADDED <file name>. It
# never changes a file that is already there. Then it prints MISSING <url> for each article of
# the publication that a docs file links (default: docs/core-philosophy.md and README.md of this
# checkout) and the folder still lacks. It prints FEED <reason> when the feed cannot be read, and
# for each of its items that cannot be used or saved. --folder replaces the folder, for a trial.
# selfcheck runs sync on a sample feed in a temporary folder, without the network.
# Exit codes: sync 0 done, also with MISSING lines; 1 a FEED line was printed; 2 usage error, or
# a config, a docs file or a folder that cannot be used. selfcheck 0 pass, 1 fail.

import argparse
import contextlib
import datetime
import difflib
import email.utils
import http.client
import io
import itertools
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
from html.parser import HTMLParser

HERE = os.path.dirname(os.path.abspath(__file__))
USER_AGENT = "Mozilla/5.0 (feed reader)"
NS = {"content": "http://purl.org/rss/1.0/modules/content/",
      "dc": "http://purl.org/dc/elements/1.1/"}
VOID = {"br", "img", "hr", "wbr", "input", "meta", "link", "source", "embed", "col", "area"}
BLOCKS = {"p", "div", "h1", "h2", "h3", "h4", "h5", "h6", "ul", "ol", "li", "pre", "blockquote",
          "figure", "figcaption", "hr", "iframe", "table", "tr", "td", "th"}
SPACES = re.compile(r"[ \t\n\r\f]+")
# text that markdown would read as markup; an underscore inside a word is safe
HAZARD = re.compile(r"[\\*`]|(?<![^\W_])_|_(?![^\W_])|<(?=[A-Za-z/!?])|&(?=#?\w+;)"
                    r"|\[(?=[^\[\]]*\]\()")
# a line start that markdown would read as a heading, a quote, a list item, a fence or a rule
LINE_START = re.compile(r"(?m)^(?:(\d{1,9})(?=[.)](?:[ \t]|$))"
                        r"|(?=#{1,6}(?:[ \t]|$)|>|[-+](?:[ \t]|$)|~~~|[-=]+[ \t]*$))")
ARTICLE_ID = re.compile(r"-([0-9a-f]{8,})/?(?:[?#]|$)")
# a run of inline text is (text, href, bold, italic)
HREF, BOLD, ITALIC = 1, 2, 3
PLAIN = (None, False, False)


def fail(message):
    print("articles.py: " + message, file=sys.stderr)
    sys.exit(2)


# ---------------------------------------------------------------- HTML to markdown


class Node:
    def __init__(self, tag, attrs, parent):
        self.tag, self.attrs, self.parent, self.children = tag, attrs, parent, []


class Tree(HTMLParser):
    """The HTML as nodes. A child of a node is a node or a string of text."""

    # newer Python also reads an iframe as raw text, but we need the link inside it parsed
    CDATA_CONTENT_ELEMENTS = ("script", "style")

    def __init__(self):
        super().__init__()
        self.root = self.node = Node(None, {}, None)

    def handle_starttag(self, tag, attrs):
        node = Node(tag, dict(attrs), self.node)
        self.node.children.append(node)
        if tag not in VOID:
            self.node = node

    def handle_endtag(self, tag):
        node = self.node
        while node.parent and node.tag != tag:
            node = node.parent
        if node.parent:
            self.node = node.parent

    def handle_data(self, data):
        self.node.children.append(data)


def escape(text):
    return HAZARD.sub(lambda found: "\\" + found.group(), text)


def around(inner, before, after):
    """inner between two marks. The spaces and line breaks at its ends stay outside them."""
    core = inner.strip(" \n")
    if not core:
        return inner
    start = inner.index(core)
    return inner[:start] + before + core + after + inner[start + len(core):]


def target(url):
    """A URL as the destination of a markdown link or image."""
    url = urllib.parse.quote(url.strip(), safe="!#$%&'()*+,/:;=?@[]~")
    return "<%s>" % url if "(" in url or ")" in url else url


def plain(node, line_break=" "):
    return "".join(child if isinstance(child, str) else line_break if child.tag == "br"
                   else plain(child, line_break) for child in node.children)


def image(node):
    """The image as markdown, or nothing for Medium's tracking pixel."""
    src = node.attrs.get("src") or ""
    if not src or "/_/stat?" in src or node.attrs.get("width") == node.attrs.get("height") == "1":
        return ""
    alt = escape(SPACES.sub(" ", node.attrs.get("alt") or "").strip())
    return "![%s](%s)" % (re.sub(r"\\?([\[\]])", r"\\\1", alt), target(src))


def code_span(text):
    text = SPACES.sub(" ", text)
    ticks = "`" * (1 + max(map(len, re.findall("`+", text)), default=0))
    pad = " " if "`" in (text.strip(" ")[:1], text.strip(" ")[-1:]) else ""
    return around(text, ticks + pad, pad + ticks)


def link(inner, href):
    if inner.strip(" \n") == escape(href) and re.fullmatch(r"[A-Za-z][\w+.-]*:[^\s<>]+", href):
        return inner.replace(escape(href), "<%s>" % href)
    return around(inner, "[", "](%s)" % target(href))


def inline(nodes, style, runs):
    """Adds the text of the nodes to runs, each piece with the styles it stands in."""
    for node in nodes:
        if isinstance(node, str):
            runs.append((escape(SPACES.sub(" ", node)),) + style)
        elif node.tag == "br":
            runs.append(("\n",) + style)
        elif node.tag == "img":
            runs.append((image(node),) + style)
        elif node.tag == "code":
            runs.append((code_span(plain(node)),) + style)
        elif node.tag not in ("script", "style"):
            href, bold, italic = style
            if node.tag == "a":
                href = node.attrs.get("href") or href
            inline(node.children, (href, bold or node.tag in ("strong", "b"),
                                   italic or node.tag in ("em", "i")), runs)
    return runs


def nest(runs, styles=(HREF, BOLD, ITALIC)):
    """The runs as markdown. The style that cuts through the fewest spans of the other styles
    splits the runs first, so a link or an emphasis stays in one piece where it can."""
    if not styles:
        return "".join(run[0] for run in runs)

    def cuts(style):
        return sum(1 for a, b in zip(runs, runs[1:]) for other in styles
                   if other != style and a[style] != b[style] and a[other] and a[other] == b[other])

    outer = min(styles, key=cuts)
    rest = tuple(style for style in styles if style != outer)
    out = ""
    for value, group in itertools.groupby(runs, key=lambda run: run[outer]):
        inner = nest(list(group), rest)
        if value and outer == HREF:
            inner = link(inner, value)
        elif value:
            mark = "**" if outer == BOLD else "*"
            inner = around(inner, mark, mark)
        out += inner
    return out


def flow(runs):
    """One paragraph as markdown. A line break in it is a single newline."""
    text = nest([run for run in runs if run[0]])
    return re.sub(r" *\n[ \n]*", "\n", re.sub(r" {2,}", " ", text)).strip(" \n")


def paragraph(runs):
    return LINE_START.sub(r"\1\\", flow(runs)).replace("\n", "  \n")


def is_block(node):
    return not isinstance(node, str) and (
        node.tag in BLOCKS or any(is_block(child) for child in node.children))


def blocks(nodes):
    """The markdown blocks of a container's children. Inline ones in a row make a paragraph."""
    out, runs = [], []
    for node in nodes:
        if is_block(node):
            out.append(paragraph(runs))
            out.extend(block(node))
            runs = []
        else:
            inline([node], PLAIN, runs)
    out.append(paragraph(runs))
    return [text for text in out if text]


def block(node):
    tag = node.tag
    if tag == "hr":
        return ["* * *"]
    if tag == "pre":
        code = plain(node, "\n").strip("\n")
        ticks = "`" * max(3, 1 + max(map(len, re.findall("`+", code)), default=0))
        return ["%s\n%s\n%s" % (ticks, code, ticks)] if code.strip() else []
    if re.fullmatch("h[1-6]", tag):
        title = flow(inline(node.children, PLAIN, [])).replace("\n", " ")
        return ["#" * max(int(tag[1]) - 1, 2) + " " + title] if title else []
    if tag in ("ul", "ol"):
        items = []
        for item in node.children:
            if getattr(item, "tag", None) == "li":
                mark = "%d. " % (len(items) + 1) if tag == "ol" else "- "
                body = "\n\n".join(blocks(item.children))
                items.append((mark + re.sub(r"\n(?=.)", "\n" + " " * len(mark), body)).rstrip())
        return ["\n".join(items)] if items else []
    italic = (None, False, True)
    if tag == "figcaption":
        if not plain(node).strip():
            return []
        return [paragraph(inline(node.children, italic, [("Figure: ",) + italic]))]
    if tag == "iframe":
        # what the iframe holds, such as a link to the embed, stays on the same line
        src = (node.attrs.get("src") or "").strip()
        runs = [("Embed: ",) + italic, (escape(src), src or None, False, True), (" ",) + italic]
        return [paragraph(inline(node.children, italic, runs))]
    inner = blocks(node.children)
    if tag == "blockquote" and inner:
        lines = "\n\n".join(inner).split("\n")
        return ["\n".join("> " + line if line else ">" for line in lines)]
    return inner


def to_markdown(html):
    tree = Tree()
    tree.feed(html)
    tree.close()
    return "\n\n".join(blocks(tree.root.children))


# ---------------------------------------------------------------- the feed and the folder


def article_id(url):
    """The hex string that ends the path of an article's URL, or None."""
    found = ARTICLE_ID.search(url.strip())
    return found.group(1) if found else None


def held(folder):
    """The ids of the articles that a file of the folder names in its `- URL:` line."""
    ids = set()
    try:
        for name in sorted(os.listdir(folder)) if os.path.isdir(folder) else []:
            if not name.endswith(".md"):
                continue
            with open(os.path.join(folder, name), encoding="utf-8", errors="replace") as f:
                for line in f:
                    if line.startswith("- URL:"):
                        ids.add(article_id(line[6:]))
                    if line.startswith(("- URL:", "* * *")):
                        break
    except OSError as err:
        fail("cannot read %s: %s" % (folder, err))
    return ids - {None}


def publication(feed_url):
    """The URL that the publication's articles start with: the feed's, without `feed`."""
    parts = urllib.parse.urlsplit(feed_url)
    path = [part for part in parts.path.split("/") if part]
    if "feed" in path:
        path.remove("feed")
    return "/".join(["%s://%s" % (parts.scheme, parts.netloc)] + path)


def linked(docs, base):
    """The article URLs of the publication in the docs files, each once, in the order found."""
    urls = []
    for path in docs:
        try:
            with open(path, encoding="utf-8") as f:
                text = f.read()
        except (OSError, ValueError) as err:
            fail("cannot read %s: %s" % (path, err))
        for url in re.findall(re.escape(base) + r"/[^\s<>\"')\]]+", text):
            url = re.split("[?#]", url)[0].rstrip(".,;:")
            if article_id(url) and url not in urls:
                urls.append(url)
    return urls


def fetch(url):
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(request, timeout=60) as response:
        return response.read()


def field(item, tag):
    return SPACES.sub(" ", item.findtext(tag, "", NS) or "").strip()


def page(item, url, ident, feed_url, today):
    """The file name and the text for a feed item. A ValueError says what the item lacks."""
    try:
        published = email.utils.parsedate_to_datetime(field(item, "pubDate")).date().isoformat()
    except (TypeError, ValueError):
        raise ValueError("no publication date for " + url) from None
    body = to_markdown(item.findtext("content:encoded", "", NS) or "")
    if not body:
        raise ValueError("no full body for " + url)
    slug = urllib.parse.unquote(url.rstrip("/").rsplit("/", 1)[-1][:-len(ident) - 1])
    name = "%s-%s.md" % (published, re.sub(r"[^\w.-]+", "-", slug))
    head = ["# " + escape(field(item, "title") or slug), "",
            "- Author: " + (field(item, "dc:creator") or "unknown"),
            "- Published: " + published,
            "- URL: " + url,
            "- Captured: %s, full body from the publication feed %s" % (today, feed_url)]
    return name, "\n".join(head + ["", "* * *", "", body, ""])


def sync(feed_url, folder, docs, today, fetch=fetch):
    """Prints the ADDED, FEED and MISSING lines and returns the exit code."""
    ids, code = held(folder), 0
    urls = linked(docs, publication(feed_url))

    def unusable(reason):
        nonlocal code
        code = 1
        print("FEED " + " ".join(str(reason).split()))

    try:
        items = list(ET.fromstring(fetch(feed_url)).iter("item"))
        if not items:
            unusable("no item in the feed " + feed_url)
    except (OSError, http.client.HTTPException, ValueError, ET.ParseError) as err:
        items = []
        unusable("cannot read the feed %s: %s" % (feed_url, err))
    for item in items:
        url = re.split("[?#]", field(item, "link"))[0]
        ident = article_id(url)
        if ident in ids:
            continue
        try:
            if not ident or not re.fullmatch(r"https?://\S+", url):
                raise ValueError("an item's link is not an article URL: " + (url or "no link"))
            name, text = page(item, url, ident, feed_url, today)
        except ValueError as err:
            unusable(err)
            continue
        path = os.path.join(folder, name)
        try:
            os.makedirs(folder, exist_ok=True)
        except OSError as err:
            fail("cannot create %s: %s" % (folder, err))
        # the text is in a file of another name until all of it is written: an article cut
        # short under its own name would count as held and never be fetched again
        unfinished = path + ".part"
        try:
            with open(unfinished, "w", encoding="utf-8") as f:
                f.write(text)
            # a link, unlike a rename, never replaces a file that is already there
            os.link(unfinished, path)
        except FileExistsError:
            unusable("cannot save %s: %s is already there and does not name it in a `- URL:` line"
                     % (url, name))
            continue
        except OSError as err:
            fail("cannot write %s: %s" % (path, err))
        finally:
            with contextlib.suppress(OSError):
                os.remove(unfinished)
        ids.add(ident)
        print("ADDED " + name)
    for url in urls:
        if article_id(url) not in ids:
            print("MISSING " + url)
    return code


def feed_url():
    path = os.path.join(HERE, "config.json")
    try:
        with open(path, encoding="utf-8") as f:
            url = json.load(f).get("articles_feed")
    except (OSError, ValueError, AttributeError) as err:
        fail("cannot read %s: %s" % (path, err))
    if not isinstance(url, str) or not re.fullmatch(r"https?://\S+", url):
        fail("%s needs articles_feed, the http(s) URL of the publication's feed" % path)
    return url


def main_checkout():
    def rev_parse(folder, *what):
        return subprocess.run(("git", "-C", folder, "rev-parse") + what, capture_output=True,
                              text=True)

    out = rev_parse(HERE, "--path-format=absolute", "--git-common-dir")
    if out.returncode != 0:
        fail("cannot find the main checkout: " + out.stderr.strip())
    common = out.stdout.strip()
    main = os.path.dirname(common)
    # in a submodule, or with the git directory elsewhere, that folder is not the main checkout
    top = rev_parse(main, "--show-toplevel")
    if (os.path.basename(common) != ".git" or top.returncode != 0
            or not os.path.samefile(top.stdout.rstrip("\n"), main)):
        fail("%s is not the .git folder of a main checkout: a sweep cannot run in a submodule "
             "or with the git directory elsewhere" % common)
    return main


def default_folder():
    return os.path.join(main_checkout(), "test", "quality-sweep", "runs", "articles")


# ---------------------------------------------------------------- selfcheck


SAMPLE_URL = "https://example.com/feed/sample"
SAMPLE_FEED = """<?xml version="1.0" encoding="UTF-8"?>
<rss xmlns:dc="http://purl.org/dc/elements/1.1/"
     xmlns:content="http://purl.org/rss/1.0/modules/content/" version="2.0"><channel>
<title><![CDATA[Sample publication - Medium]]></title>
<item>
<title><![CDATA[Small steps, fewer surprises]]></title>
<link>https://example.com/sample/small-steps-0123456789ab?source=rss----1</link>
<dc:creator><![CDATA[Ada Example]]></dc:creator>
<pubDate>Tue, 13 Oct 2026 08:26:52 GMT</pubDate>
<content:encoded><![CDATA[<h3>Why small steps</h3>
<p>Review <strong>each step </strong>before the next. <em>More is in
</em><strong><em>/split-plan</em></strong><em> below.</em></p>
<p>Files like *.PLAN.md or &lt;name&gt;_notes stay local.<br> See
<a href="https://example.com/a_(b)">the <strong>docs</strong></a> or
<a href="https://example.com/x">https://example.com/x</a>.</p>
<h4><strong>Steps</strong></h4>
<ul><li>Split the plan</li><li>Run <code>git status</code> often</li></ul>
<ol><li>First</li><li>Second</li></ol>
<pre>git clone a &amp;&amp; cd a<br>```<br>  a fence inside<br>```</pre>
<blockquote>“One line”<br>“Another line”</blockquote>
<figure><img alt="" src="https://example.com/max/1024/1*ab_c.png" /><figcaption>Photo by
<a href="https://example.com/p"><strong>A Photographer</strong></a></figcaption></figure>
<figure><img alt="A diagram" src="https://example.com/d.png" /></figure>
<img src="https://example.com/_/stat?event=post.clientViewed&postId=0123456789ab" width="1"
height="1" alt=""><hr>
<p><a href="https://example.com/sample/small-steps-0123456789ab">Small steps</a> was
published on Medium.</p>]]></content:encoded>
</item>
<item>
<title>Held already</title>
<link>https://example.com/sample/held-already-fedcba987654?source=rss----1</link>
<dc:creator>Ada Example</dc:creator>
<pubDate>Mon, 05 Oct 2026 10:00:00 GMT</pubDate>
<content:encoded><![CDATA[<p>The text in the feed.</p>]]></content:encoded>
</item>
</channel></rss>
"""
SAMPLE_TEXT = "\n".join([
    "# Small steps, fewer surprises",
    "",
    "- Author: Ada Example",
    "- Published: 2026-10-13",
    "- URL: https://example.com/sample/small-steps-0123456789ab",
    "- Captured: 2027-01-02, full body from the publication feed https://example.com/feed/sample",
    "",
    "* * *",
    "",
    "## Why small steps",
    "",
    "Review **each step** before the next. *More is in **/split-plan** below.*",
    "",
    r"Files like \*.PLAN.md or \<name>\_notes stay local.  ",
    "See [the **docs**](<https://example.com/a_(b)>) or <https://example.com/x>.",
    "",
    "### **Steps**",
    "",
    "- Split the plan",
    "- Run `git status` often",
    "",
    "1. First",
    "2. Second",
    "",
    "````",
    "git clone a && cd a",
    "```",
    "  a fence inside",
    "```",
    "````",
    "",
    "> “One line”  ",
    "> “Another line”",
    "",
    "![](https://example.com/max/1024/1*ab_c.png)",
    "",
    "*Figure: Photo by [**A Photographer**](https://example.com/p)*",
    "",
    "![A diagram](https://example.com/d.png)",
    "",
    "* * *",
    "",
    "[Small steps](https://example.com/sample/small-steps-0123456789ab) was published on Medium.",
    ""])
SAMPLE_SAVED = """# Held already

- Author: Ada Example
- Published: 2026-10-05
- URL: https://example.com/sample/held-already-fedcba987654
- Captured: 2026-11-01, full body read in a browser

* * *

The text that was saved by hand.
"""
SAMPLE_DOCS = """[held](https://example.com/sample/held-already-fedcba987654?source=friends)
[added](https://example.com/sample/small-steps-0123456789ab).
[absent](https://example.com/sample/not-in-the-feed-0a1b2c3d4e5f) and once more:
https://example.com/sample/not-in-the-feed-0a1b2c3d4e5f.
[the publication](https://example.com/sample) [a tag](https://example.com/sample/tagged/agents)
[elsewhere](https://example.com/other/another-article-123456789abc)
"""


def selfcheck():
    failed = []

    def check(name, ok):
        print("%s %s" % ("ok  " if ok else "FAIL", name))
        if not ok:
            failed.append(name)

    def read(path):
        with open(path, encoding="utf-8") as f:
            return f.read()

    def write(path, text):
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)

    def run(feed, folder):
        """The lines that a sync prints, and its exit code. No feed: it cannot be fetched."""
        def sample(url):
            if feed is None:
                raise OSError("the selfcheck has no network")
            return feed.encode("utf-8")

        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = sync(SAMPLE_URL, folder, [docs], "2027-01-02", sample)
        return out.getvalue().splitlines(), code

    article = "https://example.com/sample/"
    name = "2026-10-13-small-steps.md"
    missing = "MISSING " + article + "not-in-the-feed-0a1b2c3d4e5f"
    tmp = tempfile.mkdtemp(prefix="articles-selfcheck-")
    try:
        folder, empty, taken, docs = (os.path.join(tmp, part) for part in (
            "articles", "empty", "taken", "docs.md"))
        os.mkdir(folder)
        write(os.path.join(folder, "saved-by-hand.md"), SAMPLE_SAVED)
        # what a sync that was killed while it wrote leaves behind
        write(os.path.join(folder, name + ".part"), "# Small steps, fewer\n")
        write(docs, SAMPLE_DOCS)
        os.mkdir(taken)
        write(os.path.join(taken, name), "# A note with the name of the article\n")

        check("the id of an article is the hex string that ends the path of its URL",
              article_id("https://medium.com/p/step-by-step-2e0ba30ddf73?source=rss") ==
              "2e0ba30ddf73" and article_id("https://medium.com/engineering-in-the-age-of-ai")
              is None)
        check("a sync adds the article that the folder lacks, and names the linked one it lacks",
              run(SAMPLE_FEED, folder) == (["ADDED " + name, missing], 0))
        added = os.path.join(folder, name)
        text = read(added) if os.path.exists(added) else ""
        check("the added file has the header and the markdown expected for the sample",
              text == SAMPLE_TEXT)
        if text != SAMPLE_TEXT:
            print("\n".join(difflib.unified_diff(SAMPLE_TEXT.split("\n"), text.split("\n"),
                                                 "expected", "written", lineterm="")))
        check("the article that a file names by another file name is not added again, and no "
              "unfinished file stays", sorted(os.listdir(folder)) == [name, "saved-by-hand.md"])
        check("a second sync adds nothing", run(SAMPLE_FEED, folder) == ([missing], 0))
        check("no sync changes a file that was there",
              read(os.path.join(folder, "saved-by-hand.md")) == SAMPLE_SAVED
              and read(added) == text)
        for case, feed in (("fetched", None), ("parsed", "<rss><channel>")):
            lines, code = run(feed, folder)
            check("a feed that cannot be %s: a FEED line, exit code 1, MISSING still printed"
                  % case, code == 1 and len(lines) == 2 and lines[0].startswith("FEED cannot read")
                  and lines[1] == missing)
        lines, code = run("<rss><channel></channel></rss>", folder)
        check("a feed without items: a FEED line and exit code 1",
              (lines, code) == (["FEED no item in the feed " + SAMPLE_URL, missing], 1))
        lines, code = run(re.sub(r"(?s)<content:encoded>.*?</content:encoded>", "", SAMPLE_FEED),
                          empty)
        check("an item without a full body is not saved: a FEED line and exit code 1",
              code == 1 and not os.path.exists(empty) and lines[:2] == [
                  "FEED no full body for " + article + "small-steps-0123456789ab",
                  "FEED no full body for " + article + "held-already-fedcba987654"])
        lines, code = run(SAMPLE_FEED, taken)
        check("a file name that is taken: a FEED line, exit code 1, the other items still added",
              (lines, code) == ([
                  "FEED cannot save %ssmall-steps-0123456789ab: %s is already there and does "
                  "not name it in a `- URL:` line" % (article, name),
                  "ADDED 2026-10-05-held-already.md",
                  "MISSING " + article + "small-steps-0123456789ab", missing], 1)
              and read(os.path.join(taken, name)) == "# A note with the name of the article\n")
        check("a line that starts like a list item or a code fence is escaped, a heading is not",
              to_markdown("<p>- a<br>+ b<br>1. c<br>2026. A year<br>3) d<br>~~~ e<br>1.5 f</p>"
                          "<ul><li>2. g</li></ul><h3>1. A title</h3>") == "\n".join([
                              r"\- a  ", r"\+ b  ", r"1\. c  ", r"2026\. A year  ", r"3\) d  ",
                              r"\~~~ e  ", "1.5 f", "", r"- 2\. g", "", "## 1. A title"]))
        check("an embed leaves one line with its address",
              to_markdown('<figure><iframe src="https://example.com/e?a=1" width="700"></iframe>'
                          '</figure><iframe src=""><a href="https://example.com/m/href">'
                          'https://example.com/m/href</a></iframe><iframe></iframe>')
              == "*Embed: <https://example.com/e?a=1>*\n\n"
                 "*Embed: <https://example.com/m/href>*\n\n*Embed:*")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    print("FAIL selfcheck" if failed else "PASS selfcheck")
    return 1 if failed else 0


# ---------------------------------------------------------------- command line


def main(argv):
    parser = argparse.ArgumentParser(
        prog="articles.py", description="Copies of the publication's articles: QUALITY-SWEEP.md.")
    commands = parser.add_subparsers(dest="command", required=True)
    sync_args = commands.add_parser("sync", help="add what the feed has and the folder lacks")
    sync_args.add_argument("--folder", help="use this folder, not the one of the main checkout")
    sync_args.add_argument("--docs", nargs="+", metavar="FILE",
                           help="the files whose links to articles are checked")
    commands.add_parser("selfcheck", help="check this script on a sample feed, without network")
    args = parser.parse_args(argv)
    if args.command == "selfcheck":
        return selfcheck()
    root = os.path.dirname(os.path.dirname(HERE))
    docs = args.docs or [os.path.join(root, "docs", "core-philosophy.md"),
                         os.path.join(root, "README.md")]
    return sync(feed_url(), args.folder or default_folder(), docs,
                datetime.date.today().isoformat())


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
