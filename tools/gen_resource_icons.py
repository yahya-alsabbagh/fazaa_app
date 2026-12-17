# يرسم أيقونات الطاقة والفولاذ والرقائق والجواهر بأسلوب مجسّم قريب من رسومات
# اللعبة: إضاءة من الأعلى يساراً وحد داكن رفيع. الناتج 192 بكسل مقصوص على الرسمة.
# الاستعمال: python tools/gen_resource_icons.py <مجلد الإخراج>
# ثم انقل steel وenergy وmicrochips إلى assets/images/rss/ وgem إلى assets/images/ui/.
import sys, math
from PIL import Image, ImageDraw, ImageFilter, ImageChops

S = 4  # تكبير للرسم ثم تصغير لنعومة الحواف
N = 256
W = N * S


def canvas():
    return Image.new('RGBA', (W, W), (0, 0, 0, 0))


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(len(a)))


def poly_grad(img, pts, c1, c2, angle=90, outline=None, ow=0):
    """مضلع بتدرج خطي (الزاوية 90 = من الأعلى للأسفل)."""
    mask = Image.new('L', img.size, 0)
    ImageDraw.Draw(mask).polygon([(x * S, y * S) for x, y in pts], fill=255)
    xs = [p[0] for p in pts]; ys = [p[1] for p in pts]
    x0, x1, y0, y1 = min(xs) * S, max(xs) * S, min(ys) * S, max(ys) * S
    grad = Image.new('RGBA', img.size)
    gd = ImageDraw.Draw(grad)
    a = math.radians(angle)
    dx, dy = math.cos(a), math.sin(a)
    # إسقاط كل سطر على اتجاه التدرج (تقريب بخطوط أفقية أو عمودية)
    if abs(dy) >= abs(dx):
        for y in range(int(y0), int(y1) + 1):
            t = (y - y0) / max(1, y1 - y0)
            if dy < 0: t = 1 - t
            gd.line([(x0, y), (x1, y)], fill=lerp(c1, c2, t))
    else:
        for x in range(int(x0), int(x1) + 1):
            t = (x - x0) / max(1, x1 - x0)
            if dx < 0: t = 1 - t
            gd.line([(x, y0), (x, y1)], fill=lerp(c1, c2, t))
    img.paste(grad, (0, 0), mask)
    if outline:
        ImageDraw.Draw(img).line([(x * S, y * S) for x, y in pts + [pts[0]]], fill=outline, width=ow * S, joint='curve')


def shadow(img, ellipse, alpha=110, blur=10):
    return img  # الظل معطّل: الأيقونات صغيرة في الواجهة.
    sh = Image.new('RGBA', img.size, (0, 0, 0, 0))
    ImageDraw.Draw(sh).ellipse([v * S for v in ellipse], fill=(0, 0, 0, alpha))
    sh = sh.filter(ImageFilter.GaussianBlur(blur * S))
    return Image.alpha_composite(sh, img)


def finish(img, path, size=N):
    img = img.crop(img.getbbox())
    w, h = img.size
    m = max(w, h)
    sq = Image.new('RGBA', (m, m), (0, 0, 0, 0))
    sq.paste(img, ((m - w) // 2, (m - h) // 2))
    sq.resize((192, 192), Image.LANCZOS).save(path, optimize=True)


OUT = sys.argv[1]
DARK = (38, 30, 20, 255)

# ── الفولاذ: سبيكتان مكدّستان بشكل متساوي القياس ──────────────────────
def ingot(img, cx, cy, w, h, d):
    # w: نصف الطول على المحور الأيمن، d: نصف العرض على المحور الأيسر، h: الارتفاع
    k = 0.5
    taper = 0.78
    top = [
        (cx - d * taper, cy - h - d * k * taper + 0),
    ]
    # نقاط القاعدة (معيّن)
    def iso(u, v, z):  # u على المحور الأيمن، v على الأيسر
        return (cx + u - v, cy + (u + v) * k - z)
    A = iso(w, -d, 0); B = iso(w, d, 0); C = iso(-w, d, 0); D = iso(-w, -d, 0)
    ti = taper
    At = iso(w * 0.9, -d * ti, h); Bt = iso(w * 0.9, d * ti, h); Ct = iso(-w * 0.9, d * ti, h); Dt = iso(-w * 0.9, -d * ti, h)
    # الوجه الأمامي الأيسر (C-B) والأيمن (B-A)
    poly_grad(img, [C, B, Bt, Ct], (120, 132, 145, 255), (70, 80, 92, 255), 90, DARK, 3)
    poly_grad(img, [B, A, At, Bt], (160, 172, 184, 255), (95, 106, 118, 255), 90, DARK, 3)
    poly_grad(img, [Dt, At, Bt, Ct], (235, 240, 246, 255), (168, 180, 192, 255), 0, DARK, 3)
    # لمعة على الوجه العلوي
    hl = [lerp(Ct, Dt, 0.15), lerp(Bt, At, 0.15), lerp(Bt, At, 0.3), lerp(Ct, Dt, 0.3)]
    ImageDraw.Draw(img).polygon([(x * S, y * S) for x, y in hl], fill=(255, 255, 255, 120))

img = canvas()
ingot(img, 112, 176, 62, 34, 26)
ingot(img, 150, 196, 62, 34, 26)
ingot(img, 128, 142, 62, 34, 26)
img = shadow(img, (40, 200, 230, 246))
finish(img, OUT + '/steel.png')

# ── الطاقة: خلية بطارية عسكرية عليها صاعقة ─────────────────────────
img = canvas()
d = ImageDraw.Draw(img)
# جسم أسطواني
bx0, bx1, by0, by1 = 78, 178, 58, 214
poly_grad(img, [(bx0, by0), (bx1, by0), (bx1, by1), (bx0, by1)], (98, 112, 58, 255), (98, 112, 58, 255))
# تظليل أسطواني أفقي
for i in range(bx0 * S, bx1 * S):
    t = (i - bx0 * S) / ((bx1 - bx0) * S)
    shade = 0.55 + 0.75 * math.sin(math.pi * min(1, t * 1.15))
    col = lerp((40, 48, 22), (150, 168, 92), min(1, max(0, (shade - 0.55) / 0.75)))
    d.line([(i, by0 * S), (i, by1 * S)], fill=col + (255,))
d.ellipse([bx0 * S, (by1 - 14) * S, bx1 * S, (by1 + 14) * S], fill=(46, 54, 26, 255))
d.rectangle([bx0 * S, (by0) * S, bx1 * S, (by1) * S], outline=None)
# حلقات معدنية
for yy in (by0 + 6, by1 - 10):
    for i in range(bx0 * S, bx1 * S):
        t = (i - bx0 * S) / ((bx1 - bx0) * S)
        g = int(110 + 120 * math.sin(math.pi * t))
        d.line([(i, yy * S), (i, (yy + 10) * S)], fill=(g, g - 6, g - 20, 255))
# الغطاء العلوي
d.ellipse([bx0 * S, (by0 - 14) * S, bx1 * S, (by0 + 14) * S], fill=(196, 190, 170, 255), outline=DARK, width=3 * S)
d.ellipse([(118) * S, (by0 - 26) * S, (138) * S, (by0 - 6) * S], fill=(210, 200, 170, 255), outline=DARK, width=3 * S)
d.rectangle([118 * S, (by0 - 16) * S, 138 * S, (by0 - 2) * S], fill=(170, 160, 130, 255))
d.ellipse([118 * S, (by0 - 24) * S, 138 * S, (by0 - 10) * S], fill=(225, 216, 190, 255), outline=DARK, width=2 * S)
# الحد الخارجي
d.line([(bx0 * S, by0 * S), (bx0 * S, by1 * S)], fill=DARK, width=3 * S)
d.line([(bx1 * S, by0 * S), (bx1 * S, by1 * S)], fill=DARK, width=3 * S)
d.arc([bx0 * S, (by1 - 14) * S, bx1 * S, (by1 + 14) * S], 0, 180, fill=DARK, width=3 * S)
# الصاعقة
bolt = [(140, 88), (104, 146), (126, 146), (112, 196), (156, 132), (133, 132), (148, 88)]
poly_grad(img, bolt, (255, 232, 120, 255), (236, 150, 30, 255), 90, (90, 50, 10, 255), 3)
img = shadow(img, (60, 198, 200, 236))
finish(img, OUT + '/energy.png')

# ── الرقائق: شريحة مربعة بأرجل نحاسية ─────────────────────────────
img = canvas()
d = ImageDraw.Draw(img)
def iso2(x, y, z=0, cx=128, cy=132, k=0.5):
    return (cx + (x - y) * 0.9, cy + (x + y) * k * 0.9 - z)
s = 70
# لوحة خضراء تحت الشريحة
pcb = [iso2(-s - 24, -s - 24), iso2(s + 24, -s - 24), iso2(s + 24, s + 24), iso2(-s - 24, s + 24)]
pcb_d = [iso2(s + 24, -s - 24, -10), iso2(s + 24, s + 24, -10), iso2(-s - 24, s + 24, -10)]
poly_grad(img, [pcb[1], pcb[2], pcb_d[1], pcb_d[0]], (40, 90, 50, 255), (25, 60, 32, 255), 90, DARK, 2)
poly_grad(img, [pcb[2], pcb[3], pcb_d[2], pcb_d[1]], (30, 70, 40, 255), (20, 50, 28, 255), 90, DARK, 2)
poly_grad(img, pcb, (70, 140, 80, 255), (45, 105, 58, 255), 90, DARK, 2)
# مسارات نحاسية
for i in range(-3, 4):
    a = iso2(i * 20, -s - 22); b = iso2(i * 20, -s + 4)
    d.line([(a[0] * S, a[1] * S), (b[0] * S, b[1] * S)], fill=(214, 170, 80, 255), width=4 * S)
    a = iso2(-s - 22, i * 20); b = iso2(-s + 4, i * 20)
    d.line([(a[0] * S, a[1] * S), (b[0] * S, b[1] * S)], fill=(214, 170, 80, 255), width=4 * S)
    a = iso2(s + 22, i * 20); b = iso2(s - 4, i * 20)
    d.line([(a[0] * S, a[1] * S), (b[0] * S, b[1] * S)], fill=(214, 170, 80, 255), width=4 * S)
    a = iso2(i * 20, s + 22); b = iso2(i * 20, s - 4)
    d.line([(a[0] * S, a[1] * S), (b[0] * S, b[1] * S)], fill=(214, 170, 80, 255), width=4 * S)
# جسم الشريحة
h = 16
top = [iso2(-s, -s, h), iso2(s, -s, h), iso2(s, s, h), iso2(-s, s, h)]
bot = [iso2(-s, -s), iso2(s, -s), iso2(s, s), iso2(-s, s)]
poly_grad(img, [bot[1], bot[2], top[2], top[1]], (70, 72, 78, 255), (40, 42, 46, 255), 90, DARK, 2)
poly_grad(img, [bot[2], bot[3], top[3], top[2]], (52, 54, 60, 255), (30, 32, 36, 255), 90, DARK, 2)
poly_grad(img, top, (96, 100, 108, 255), (54, 57, 63, 255), 90, DARK, 3)
inner = [iso2(-s + 22, -s + 22, h), iso2(s - 22, -s + 22, h), iso2(s - 22, s - 22, h), iso2(-s + 22, s - 22, h)]
poly_grad(img, inner, (200, 176, 110, 255), (150, 120, 60, 255), 90, (60, 45, 20, 255), 2)
dot = iso2(-s + 12, -s + 12, h)
d.ellipse([(dot[0] - 4) * S, (dot[1] - 3) * S, (dot[0] + 4) * S, (dot[1] + 3) * S], fill=(30, 30, 30, 255))
img = shadow(img, (30, 190, 226, 240), 90)
finish(img, OUT + '/microchips.png')

# ── الجوهرة: ماسة مقطوعة بأوجه ملوّنة ─────────────────────────────
img = canvas()
cx, top_y, gird_y, bot_y = 128, 60, 112, 214
L, R = 40, 216
tl, tr = 84, 172
crown = [(L, gird_y), (tl, top_y), (tr, top_y), (R, gird_y)]
c_hi = (226, 200, 255, 255); c_mid = (170, 120, 230, 255); c_dk = (98, 56, 160, 255); c_dd = (68, 34, 120, 255)
# وجوه التاج
poly_grad(img, [(L, gird_y), (tl, top_y), (106, gird_y)], c_mid, c_dk, 90)
poly_grad(img, [(tl, top_y), (cx, top_y), (106, gird_y)], c_hi, c_mid, 90)
poly_grad(img, [(cx, top_y), (106, gird_y), (150, gird_y)], (245, 230, 255, 255), c_hi, 90)
poly_grad(img, [(cx, top_y), (tr, top_y), (150, gird_y)], c_hi, c_mid, 90)
poly_grad(img, [(tr, top_y), (R, gird_y), (150, gird_y)], c_mid, c_dk, 90)
# وجوه الجناح السفلي
poly_grad(img, [(L, gird_y), (106, gird_y), (cx, bot_y)], c_dk, c_dd, 90)
poly_grad(img, [(106, gird_y), (150, gird_y), (cx, bot_y)], c_mid, c_dk, 90)
poly_grad(img, [(150, gird_y), (R, gird_y), (cx, bot_y)], (130, 80, 200, 255), c_dd, 90)
d = ImageDraw.Draw(img)
edges = [[(L, gird_y), (tl, top_y), (tr, top_y), (R, gird_y), (cx, bot_y), (L, gird_y)],
         [(L, gird_y), (R, gird_y)], [(tl, top_y), (106, gird_y), (cx, top_y), (150, gird_y), (tr, top_y)],
         [(106, gird_y), (cx, bot_y), (150, gird_y)]]
for e in edges:
    d.line([(x * S, y * S) for x, y in e], fill=(50, 22, 90, 255), width=3 * S, joint='curve')
# بريق
for (x, y, r) in [(112, 82, 10), (178, 100, 5)]:
    d.polygon([((x) * S, (y - r) * S), ((x + r * 0.3) * S, (y) * S), ((x) * S, (y + r) * S), ((x - r * 0.3) * S, y * S)], fill=(255, 255, 255, 230))
    d.polygon([((x - r) * S, y * S), (x * S, (y - r * 0.3) * S), ((x + r) * S, y * S), (x * S, (y + r * 0.3) * S)], fill=(255, 255, 255, 230))
img = shadow(img, (66, 204, 190, 232), 90)
finish(img, OUT + '/gem.png')
print('ok')
