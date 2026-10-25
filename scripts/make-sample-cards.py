"""Draws the sample postcards in docs/images/sample-cards (fronts and Postcrossing-style backs).

Usage: python3 scripts/make-sample-cards.py Mailbag/Resources/Fonts docs/images/sample-cards
Needs Pillow. Everything is drawn here, so the images carry no third-party rights."""
import math, random, sys, os
from PIL import Image, ImageDraw, ImageFont, ImageFilter, ImageChops

FONTS = sys.argv[1]
OUT = sys.argv[2]
os.makedirs(OUT, exist_ok=True)

W, H = 1800, 1200

def font(name, size, axes=None):
    f = ImageFont.truetype(os.path.join(FONTS, name), size)
    if axes:
        f.set_variation_by_axes(axes)
    return f

def grain(img, amount=10, seed=0):
    rnd = random.Random(seed)
    noise = Image.effect_noise(img.size, 40).convert("L")
    noise = noise.point(lambda v: 128 + (v - 128) * amount // 40)
    rgb = Image.merge("RGB", [noise] * 3)
    return ImageChops.overlay(img.convert("RGB"), rgb)

def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))

def sky(d, w, h, top, bottom, upto=None):
    upto = upto or h
    for y in range(upto):
        d.line([(0, y), (w, y)], fill=lerp(top, bottom, y / upto))

def border(img, pad=46, color=(250, 246, 236)):
    w, h = img.size
    out = Image.new("RGB", (w, h), color)
    inner = img.resize((w - 2 * pad, h - 2 * pad), Image.LANCZOS)
    out.paste(inner, (pad, pad))
    return out

def caption(img, text, xy, size=70, fill=(250, 246, 236), anchor="la"):
    d = ImageDraw.Draw(img)
    f = font("Fraunces-Italic-Variable.ttf", size, [144, 600, 100, 1])
    d.text(xy, text, font=f, fill=fill, anchor=anchor)

# ---------- fronts ----------

def finland():
    img = Image.new("RGB", (W, H)); d = ImageDraw.Draw(img)
    sky(d, W, H, (40, 52, 92), (236, 150, 110), 640)
    d.ellipse([1180, 430, 1400, 650], fill=(250, 214, 150))
    # far hills
    d.polygon([(0, 560), (300, 500), (700, 540), (1100, 480), (1500, 530), (1800, 500), (1800, 660), (0, 660)], fill=(70, 72, 110))
    # lake
    for y in range(640, H):
        t = (y - 640) / (H - 640)
        d.line([(0, y), (W, y)], fill=lerp((214, 140, 112), (30, 42, 78), t))
    d.ellipse([1200, 660, 1380, 700], fill=(246, 196, 140))
    for i in range(14):
        y = 700 + i * 34
        d.line([(1150 + i * 6, y), (1430 - i * 6, y)], fill=(236, 170, 126), width=3)
    # pines
    rnd = random.Random(3)
    for x in list(range(-40, 620, 46)) + list(range(1500, 1860, 52)):
        hgt = rnd.randint(260, 470); base = 660 + rnd.randint(-6, 10)
        for k in range(5):
            top = base - hgt + k * hgt // 6
            wdt = 40 + k * 16
            d.polygon([(x, top), (x - wdt, top + hgt // 3), (x + wdt, top + hgt // 3)], fill=(22, 34, 44))
        d.rectangle([x - 6, base - 30, x + 6, base], fill=(22, 34, 44))
    # cabin
    d.rectangle([700, 600, 820, 668], fill=(150, 46, 40))
    d.polygon([(690, 604), (760, 556), (830, 604)], fill=(40, 30, 34))
    d.rectangle([740, 620, 762, 642], fill=(250, 214, 150))
    img = grain(img, 8, 1)
    img = border(img)
    caption(img, "Terveisiä Suomesta", (120, 1040), 78)
    return img

def japan():
    img = Image.new("RGB", (W, H)); d = ImageDraw.Draw(img)
    sky(d, W, H, (238, 226, 204), (246, 214, 186), H)
    d.ellipse([1240, 150, 1520, 430], fill=(200, 69, 58))
    d.polygon([(260, 900), (900, 260), (1540, 900)], fill=(47, 93, 168))
    d.polygon([(760, 400), (900, 260), (1040, 400), (990, 380), (950, 420), (900, 380), (850, 430), (810, 384)], fill=(250, 246, 236))
    # waves
    for row in range(5):
        y = 860 + row * 70
        col = lerp((31, 42, 68), (47, 93, 168), row / 5)
        d.rectangle([0, y + 30, W, H], fill=col)
        for x in range(-100, W + 200, 180):
            off = (row % 2) * 90
            d.pieslice([x + off, y, x + off + 180, y + 90], 180, 360, fill=col)
            d.arc([x + off + 20, y + 16, x + off + 160, y + 90], 200, 340, fill=(250, 246, 236), width=5)
    # cherry branch
    d.line([(0, 120), (300, 200), (520, 170)], fill=(70, 40, 40), width=14)
    d.line([(300, 200), (380, 300)], fill=(70, 40, 40), width=9)
    rnd = random.Random(7)
    for _ in range(46):
        cx, cy = rnd.randint(40, 560), rnd.randint(90, 330)
        r = rnd.randint(12, 22)
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(236, 168, 176))
    img = grain(img, 8, 2)
    return border(img, 40)

def portugal():
    img = Image.new("RGB", (W, H)); d = ImageDraw.Draw(img)
    sky(d, W, H, (122, 178, 214), (226, 236, 232), 700)
    for y in range(700, H):
        d.line([(0, y), (W, y)], fill=lerp((56, 120, 170), (24, 66, 110), (y - 700) / 500))
    # cliff
    d.polygon([(0, 640), (520, 600), (760, 700), (820, 1200), (0, 1200)], fill=(196, 150, 96))
    d.polygon([(0, 700), (480, 680), (700, 760), (740, 1200), (0, 1200)], fill=(170, 120, 72))
    # houses
    rnd = random.Random(5)
    x = 30
    colors = [(250, 246, 236), (240, 206, 120), (220, 120, 90), (250, 246, 236), (130, 170, 210)]
    while x < 560:
        w = rnd.randint(80, 120); h = rnd.randint(90, 150); base = 650 - (x // 40)
        d.rectangle([x, base - h, x + w, base], fill=rnd.choice(colors))
        d.polygon([(x - 6, base - h), (x + w // 2, base - h - 40), (x + w + 6, base - h)], fill=(190, 82, 56))
        for wx in range(x + 14, x + w - 20, 34):
            d.rectangle([wx, base - h + 30, wx + 18, base - h + 56], fill=(47, 93, 168))
        x += w + 8
    # lighthouse
    d.polygon([(1300, 760), (1330, 360), (1400, 360), (1430, 760)], fill=(250, 246, 236))
    for k in range(4):
        y0 = 400 + k * 95
        d.polygon([(1326 - k * 7, y0), (1404 + k * 7, y0), (1408 + k * 7, y0 + 45), (1322 - k * 7, y0 + 45)], fill=(200, 69, 58))
    d.rectangle([1316, 310, 1414, 362], fill=(31, 42, 68))
    d.rectangle([1336, 320, 1394, 352], fill=(250, 220, 140))
    d.polygon([(1306, 312), (1365, 260), (1424, 312)], fill=(200, 69, 58))
    d.polygon([(1180, 760), (1560, 760), (1620, 830), (1120, 830)], fill=(90, 80, 74))
    for i in range(30):
        y = 860 + i * 11
        x0 = rnd.randint(800, 1700)
        d.line([(x0, y), (x0 + rnd.randint(40, 140), y)], fill=(150, 196, 220), width=3)
    img = grain(img, 8, 3)
    img = border(img)
    caption(img, "Cabo da Roca", (1700, 1100), 80, anchor="rs")
    return img

def netherlands():
    w, h = 1200, 1800
    img = Image.new("RGB", (w, h)); d = ImageDraw.Draw(img)
    sky(d, w, h, (150, 196, 230), (242, 238, 226), 900)
    for y in range(900, h):
        d.line([(0, y), (w, y)], fill=(86, 128, 70))
    # tulip rows converging
    rows = [(200, 50, 60), (240, 190, 60), (220, 110, 150), (200, 50, 60), (250, 246, 236), (240, 190, 60)]
    vx = 600
    for i in range(12):
        x0 = -600 + i * 220
        col = rows[i % len(rows)]
        d.polygon([(vx, 900), (vx + 4, 900), (x0 + 200, h), (x0, h)], fill=col)
    # windmill
    d.polygon([(520, 900), (550, 560), (650, 560), (680, 900)], fill=(60, 52, 60))
    d.polygon([(540, 570), (600, 500), (660, 570)], fill=(40, 34, 40))
    d.rectangle([585, 820, 615, 900], fill=(240, 206, 120))
    cx, cy = 600, 570
    for a in range(4):
        ang = math.radians(25 + a * 90)
        ex, ey = cx + 330 * math.cos(ang), cy + 330 * math.sin(ang)
        px, py = -math.sin(ang) * 40, math.cos(ang) * 40
        mx, my = cx + 70 * math.cos(ang), cy + 70 * math.sin(ang)
        d.polygon([(mx, my), (ex, ey), (ex + px, ey + py), (mx + px, my + py)], fill=(236, 228, 210), outline=(60, 52, 60))
        d.line([(cx, cy), (ex, ey)], fill=(60, 52, 60), width=8)
    d.ellipse([cx - 16, cy - 16, cx + 16, cy + 16], fill=(40, 34, 40))
    img = grain(img, 8, 4)
    img = border(img, 40)
    caption(img, "Groeten uit Holland", (600, 210), 84, fill=(31, 42, 68), anchor="mm")
    return img

def germany():
    img = Image.new("RGB", (W, H)); d = ImageDraw.Draw(img)
    sky(d, W, H, (248, 236, 214), (244, 222, 196), H)
    # skyline with a cathedral and a TV tower, flat
    d.rectangle([0, 820, W, H], fill=(47, 93, 168))
    blocks = [(80, 560), (240, 620), (360, 520), (520, 600), (980, 580), (1130, 520), (1290, 640), (1460, 560), (1620, 600)]
    for i, (x, top) in enumerate(blocks):
        d.rectangle([x, top, x + 150, 840], fill=[(200, 69, 58), (240, 190, 90), (31, 42, 68)][i % 3])
        for wy in range(top + 30, 800, 50):
            for wx in range(x + 20, x + 130, 40):
                d.rectangle([wx, wy, wx + 16, wy + 24], fill=(248, 236, 214))
    d.rectangle([690, 300, 720, 840], fill=(31, 42, 68))
    d.ellipse([655, 360, 755, 460], fill=(200, 69, 58))
    d.line([(705, 300), (705, 180)], fill=(31, 42, 68), width=8)
    d.polygon([(780, 840), (800, 380), (840, 300), (880, 380), (900, 840)], fill=(90, 72, 70))
    for y in range(880, H, 40):
        d.line([(0, y), (W, y)], fill=(80, 124, 190), width=4)
    img = grain(img, 8, 5)
    img = border(img)
    caption(img, "Berlin", (130, 230), 140, fill=(31, 42, 68))
    return img

def brazil():
    img = Image.new("RGB", (W, H)); d = ImageDraw.Draw(img)
    sky(d, W, H, (250, 196, 120), (246, 120, 90), 760)
    d.ellipse([760, 420, 1040, 700], fill=(255, 226, 150))
    d.polygon([(0, 760), (200, 420), (360, 560), (520, 300), (700, 760)], fill=(60, 50, 80))
    d.polygon([(1100, 760), (1380, 200), (1500, 360), (1800, 520), (1800, 760)], fill=(60, 50, 80))
    for y in range(740, H):
        d.line([(0, y), (W, y)], fill=lerp((246, 140, 100), (46, 122, 87), (y - 740) / 460))
    # palms
    for px, base in [(260, 1150), (1560, 1180)]:
        d.line([(px, base), (px + 40, base - 420)], fill=(40, 34, 40), width=22)
        tx, ty = px + 40, base - 420
        for a in range(0, 360, 45):
            ang = math.radians(a)
            ex, ey = tx + 210 * math.cos(ang), ty + 110 * math.sin(ang) + 40
            d.line([(tx, ty), ((tx + ex) / 2, min(ty, ey) - 30), (ex, ey)], fill=(30, 60, 50), width=18, joint="curve")
    img = grain(img, 8, 6)
    return border(img, 40)

# ---------- backs ----------

def back(card, size=(W, H)):
    w, h = size
    portrait = h > w
    img = Image.new("RGB", (w, h), (252, 249, 240)); d = ImageDraw.Draw(img)
    hand = font("Lora-Italic-Variable.ttf", 54 if not portrait else 50, [460])
    mono = font("DMMono-Medium.ttf", 40)
    small = font("DMMono-Regular.ttf", 26)
    ink = (36, 52, 110)
    # divider and fine print
    if portrait:
        d.line([(80, h * 0.55), (w - 80, h * 0.55)], fill=(150, 140, 120), width=3)
    else:
        d.line([(w * 0.55, 90), (w * 0.55, h - 90)], fill=(150, 140, 120), width=3)
    d.text((80, h - 60), "POST CARD  ·  sample card for Mailbag", font=small, fill=(150, 140, 120), anchor="ls")
    # message
    mx, my = (90, 120)
    d.text((mx, my), card["id"], font=font("Lora-Italic-Variable.ttf", 64, [700]), fill=(200, 69, 58))
    y = my + 110
    for line in card["message"]:
        d.text((mx, y), line, font=hand, fill=ink)
        y += 72
    # stamp
    sx, sy, sw, sh = w - 330, 90, 220, 270
    d.rectangle([sx - 12, sy - 12, sx + sw + 12, sy + sh + 12], fill=(250, 246, 236))
    for k in range(0, sw + 1, 22):
        for (cx, cy) in [(sx + k, sy - 12), (sx + k, sy + sh + 12)]:
            d.ellipse([cx - 7, cy - 7, cx + 7, cy + 7], fill=(252, 249, 240))
    for k in range(0, sh + 1, 22):
        for (cx, cy) in [(sx - 12, sy + k), (sx + sw + 12, sy + k)]:
            d.ellipse([cx - 7, cy - 7, cx + 7, cy + 7], fill=(252, 249, 240))
    d.rectangle([sx, sy, sx + sw, sy + sh], fill=card["stamp"])
    d.ellipse([sx + 50, sy + 60, sx + sw - 50, sy + 180], fill=(250, 246, 236))
    d.text((sx + sw / 2, sy + sh - 30), card["denom"], font=font("DMMono-Medium.ttf", 30), fill=(250, 246, 236), anchor="ms")
    # postmark
    px, py = sx - 120, sy + 160
    d.ellipse([px - 110, py - 110, px + 110, py + 110], outline=(60, 60, 70), width=5)
    d.ellipse([px - 80, py - 80, px + 80, py + 80], outline=(60, 60, 70), width=3)
    d.text((px, py), card["postmark"], font=font("DMMono-Medium.ttf", 28), fill=(60, 60, 70), anchor="mm")
    for i in range(4):
        yy = py - 60 + i * 40
        pts = [(px + 120 + t * 8, yy + 12 * math.sin(t / 2)) for t in range(40)]
        d.line(pts, fill=(60, 60, 70), width=4)
    # address
    ax = w * 0.60 if not portrait else 100
    ay = h * 0.52 if not portrait else h * 0.64
    addr_font = font("Lora-Italic-Variable.ttf", 52, [500])
    for i, line in enumerate(card["address"]):
        d.line([(ax, ay + i * 110 + 20), (w - 90, ay + i * 110 + 20)], fill=(190, 180, 160), width=2)
        d.text((ax + 10, ay + i * 110), line, font=addr_font, fill=ink, anchor="ls")
    img = grain(img, 5, hash(card["id"]) % 100)
    return img

CARDS = [
    dict(key="finland", front=finland, id="FI-4821937", stamp=(47, 93, 168), denom="2,50 €", postmark="HELSINKI",
         message=["Hei from Helsinki!", "We spent the weekend at a", "cottage by the lake, with a", "sauna and far too much", "coffee. The days are short", "now, but the sunsets are", "worth it. Happy travels!", "— Aino"],
         address=["A. Reader", "12 Example Lane", "Springfield", "USA"]),
    dict(key="japan", front=japan, id="JP-1928374", stamp=(200, 69, 58), denom="¥100", postmark="KYOTO",
         message=["Hello from Kyoto!", "The maple leaves are turning", "red in the temple gardens.", "I love writing postcards", "on rainy afternoons like", "this one. I hope it finds", "you well. — Haruki"],
         address=["A. Reader", "12 Example Lane", "Springfield", "USA"]),
    dict(key="portugal", front=portugal, id="PT-873421", stamp=(46, 122, 87), denom="1,05 €", postmark="SINTRA",
         message=["Olá!", "This is Cabo da Roca, the", "westernmost point of mainland", "Europe. It was so windy I", "nearly lost my hat. Next", "stop: pastéis de nata.", "Beijinhos, Marta"],
         address=["A. Reader", "12 Example Lane", "Springfield", "USA"]),
    dict(key="netherlands", front=netherlands, id="NL-6612045", stamp=(240, 140, 50), denom="€1,65", postmark="LEIDEN", size=(1200, 1800),
         message=["Dag uit Leiden!", "The tulip fields are just", "starting to bloom. I cycled", "out to see them this", "morning. Enjoy the colours!", "— Femke"],
         address=["A. Reader", "12 Example Lane", "Springfield, USA"]),
    dict(key="germany", front=germany, id="US-10293847", stamp=(31, 42, 68), denom="$1.70", postmark="SPRINGFIELD",
         message=["Hallo Lena!", "Greetings from across the", "ocean. Autumn here means", "apple picking and long walks.", "Your profile says you love", "skylines, so I hope this", "Berlin card makes you smile!"],
         address=["Lena M.", "Beispielstraße 4", "10115 Berlin", "Germany"]),
    dict(key="brazil", front=brazil, id="US-10288112", stamp=(200, 69, 58), denom="$1.70", postmark="SPRINGFIELD",
         message=["Olá Rafael!", "A sunset to match the ones", "you described in Rio. I've", "never seen a palm tree up", "close, so this card is a", "little wish. Boas festas!"],
         address=["Rafael S.", "Rua Exemplo 210", "Rio de Janeiro", "Brazil"]),
]

for c in CARDS:
    f = c["front"]()
    f.save(os.path.join(OUT, f"{c['key']}-front.jpg"), quality=88)
    back(c, c.get("size", (W, H))).save(os.path.join(OUT, f"{c['key']}-back.jpg"), quality=88)
    print("made", c["key"])
