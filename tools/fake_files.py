"""Files and long replies for the pretend gateway. Invented content only.

The answers of the file routes follow `dashboard/file_api` of Kiro Crew 0.17.0: `file-raw` only gives out pictures and
PDF, `file-read` only text, and a path that may not be read counts as missing.
"""

import io
import struct
import zipfile
import zlib

from aiohttp import web

HOME = "/Users/alex/site"


def png(width, height, color):
    """A small picture with a gradient and a darker frame."""
    def pixel(x, y):
        edge = 0.55 if x < 6 or y < 6 or x >= width - 6 or y >= height - 6 else 0.75 + 0.25 * y / height
        return bytes(int(part * edge) for part in color)

    rows = b"".join(b"\0" + b"".join(pixel(x, y) for x in range(width)) for y in range(height))

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b"")


def pdf():
    text = b"BT /F1 28 Tf 60 700 Td (Recipes, printed) Tj ET"
    parts = [b"<< /Type /Catalog /Pages 2 0 R >>", b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
             b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>",
             b"<< /Length %d >>\nstream\n%s\nendstream" % (len(text), text), b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"]
    out, places = b"%PDF-1.4\n", []
    for number, part in enumerate(parts, 1):
        places.append(len(out))
        out += b"%d 0 obj\n%s\nendobj\n" % (number, part)
    table = b"".join(b"%010d 00000 n \n" % place for place in places)
    return out + b"xref\n0 6\n0000000000 65535 f \n" + table + b"trailer << /Size 6 /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF" % len(out)


def archive():
    data = io.BytesIO()
    with zipfile.ZipFile(data, "w") as box:
        box.writestr("recipes.txt", "Soup\nBread\n")
    return data.getvalue()


PLAN = """# Plan for the recipe page

The page should be **easy to read**, on a phone too.

| Step | Who | Done |
|---|:---:|---:|
| Larger text | Theo | 100 % |
| Dark mode | Nora | 40 % |

- [x] Collect recipes
- [ ] Take photos

See [the notes](notes/ideas.md) and `./Recipe.swift:4`.
"""

SWIFT = "import Foundation\n\nstruct Recipe {\n    let name: String\n    let minutes: Int\n\n    var isQuick: Bool { minutes < 20 }\n}\n"

FILES = {
    f"{HOME}/plan.md": PLAN,
    f"{HOME}/notes/ideas.md": "# Ideas\n\nA page for *each season*.\n",
    f"{HOME}/Recipe.swift": SWIFT,
    f"{HOME}/recipes.pdf": pdf(),
    f"{HOME}/backup.zip": archive(),
    f"{HOME}/shots/light.png": png(300, 200, (255, 190, 90)),
    f"{HOME}/shots/dark.png": png(200, 300, (120, 110, 220)),
}
FOLDERS = {HOME, f"{HOME}/notes", f"{HOME}/shots"}

FORMATTED = """## What I changed

The page is **ready**, the *photos* are not, and ~~the old menu~~ is gone. ***Both*** themes use `border-radius: 16px`.
A lone # or | or * stays as it is, 3 * 4 = 12 and `a | b` too.<!-- keep-visible -->

| Part | State | Time |
|:-----|:-----:|-----:|
| **Header** | done | 12 min |
| `card.css` with a longer explanation that needs more than one line | in *work* | 1 h 5 min |
| Footer, see [the plan](/Users/alex/site/plan.md) | open | – |

> The text was too small.
>
> - said by *two* people
> > and by me before

---

1. First step, long enough that its text has to go on in a second line on a phone
   - a point below it
     - and one more below
2. Second step
10. Tenth step

- [x] Text is larger
- [ ] Photos are sharp

| Name | Monday | Tuesday | Wednesday | Thursday | Friday | Weekend |
|---|---|---|---|---|---|---|
| Lena | Soup and bread | Pasta | Rice with beans | Salad | Pizza | Pancakes |
| Tom | Curry | Potatoes | Lentil stew | Noodles | Fish | Waffles |

<mcwidget title="Recipe calendar" height="200">
<div class="grid"><b>raw</b></div>
</mcwidget>

[OPTIONS: Looks good | Change the *table*]"""

PICTURES = f"""Here is the page in the light:

![MyRecipes on iPhone, light and dark]({HOME}/shots/light.png)

And in the evening:

![dark.png]({HOME}/shots/dark.png)

Both use the same colours."""

PATHS = f"""These files belong to it:

- `{HOME}/plan.md`
- `{HOME}/Recipe.swift:4`
- `{HOME}/recipes.pdf`
- `{HOME}/backup.zip`
- `{HOME}/notes`
- `{HOME}/gone.md`

Run `npm test` or `/goal` yourself."""


def refused(status, message, **headers):
    return web.json_response({"error": message}, status=status, headers=headers)


def find(request):
    """The file's bytes, or the answer when there are none."""
    path = request.query.get("path", "")
    data = request["world"].uploads.get(path, FILES.get(path))
    if data is None:
        return None, refused(404, "file not found", **{"X-Path-Kind": "dir" if path in FOLDERS else "missing"})
    return (data.encode() if isinstance(data, str) else data), None


async def raw(request):
    data, problem = find(request)
    if problem:
        return problem
    if not data.startswith((b"\x89PNG", b"\xff\xd8", b"GIF8", b"%PDF")):
        return refused(403, "file content is not a recognized format")
    return web.Response(body=data, content_type="application/pdf" if data.startswith(b"%PDF") else "image/png")


async def read(request):
    data, problem = find(request)
    if problem:
        return problem
    if b"\0" in data:
        return web.Response(text="", headers={"X-File-Binary": "true"})
    return web.Response(text=data.decode())


async def download(request):
    data, problem = find(request)
    name = request.query.get("path", "").rsplit("/", 1)[-1]
    return problem or web.Response(body=data, headers={"Content-Disposition": f'attachment; filename="{name}"'})


async def kinds(request):
    paths = (await request.json())["paths"]
    uploads = request["world"].uploads
    return web.json_response({"kinds": {p: "dir" if p in FOLDERS else "file" if p in FILES or p in uploads else "missing" for p in paths}})
