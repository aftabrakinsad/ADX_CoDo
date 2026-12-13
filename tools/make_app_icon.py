# Renders the Secret Vault app icon (original design) at 1024 px. Usage: python3 tools/make_app_icon.py out.png (needs cairocffi)
import cairocffi as cairo, math, sys
S = 1024
surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, S, S)
c = cairo.Context(surf)

def squircle(ctx, x, y, w, h, r):
    ctx.new_path()
    ctx.move_to(x + r, y); ctx.line_to(x + w - r, y)
    ctx.curve_to(x + w - r*0.45, y, x + w, y + r*0.45, x + w, y + r)
    ctx.line_to(x + w, y + h - r)
    ctx.curve_to(x + w, y + h - r*0.45, x + w - r*0.45, y + h, x + w - r, y + h)
    ctx.line_to(x + r, y + h)
    ctx.curve_to(x + r*0.45, y + h, x, y + h - r*0.45, x, y + h - r)
    ctx.line_to(x, y + r)
    ctx.curve_to(x, y + r*0.45, x + r*0.45, y, x + r, y)
    ctx.close_path()

IOS = len(sys.argv) > 2 and sys.argv[2] == "--ios"   # full-bleed square; iOS applies its own mask
# body per macOS grid: 824x824 at (100,100)
bx, by, bw = 100, 100, 824
if IOS:
    c.scale(S / bw, S / bw); c.translate(-bx, -by)
# soft shadow
for i in range(24 if not IOS else 0, 0, -1):
    squircle(c, bx - i*0.4, by + 10 + i*0.6, bw + i*0.8, bw + i*0.6, 190)
    c.set_source_rgba(0, 0, 0, 0.007)
    c.fill()
if IOS:
    c.rectangle(bx, by, bw, bw)
else:
    squircle(c, bx, by, bw, bw, 185)
g = cairo.LinearGradient(0, by, 0, by + bw)
g.add_color_stop_rgb(0, 0.16, 0.22, 0.42)
g.add_color_stop_rgb(1, 0.05, 0.07, 0.17)
c.set_source(g); c.fill_preserve()
c.save(); c.clip()
# subtle top sheen
sh = cairo.LinearGradient(0, by, 0, by + 420)
sh.add_color_stop_rgba(0, 1, 1, 1, 0.10); sh.add_color_stop_rgba(1, 1, 1, 1, 0)
c.rectangle(bx, by, bw, 420); c.set_source(sh); c.fill()
c.restore()

cx, cy = 512, 520
# outer steel ring
R1, R2 = 300, 248
ring = cairo.LinearGradient(cx - R1, cy - R1, cx + R1, cy + R1)
ring.add_color_stop_rgb(0, 0.88, 0.90, 0.94)
ring.add_color_stop_rgb(0.5, 0.58, 0.62, 0.70)
ring.add_color_stop_rgb(1, 0.80, 0.83, 0.88)
c.arc(cx, cy, R1, 0, 2*math.pi); c.arc_negative(cx, cy, R2, 2*math.pi, 0)
c.set_source(ring); c.fill()
# ring inner shadow line
c.arc(cx, cy, R2, 0, 2*math.pi); c.set_line_width(6); c.set_source_rgba(0, 0, 0, 0.35); c.stroke()
# door face
face = cairo.RadialGradient(cx - 60, cy - 80, 20, cx, cy, R2)
face.add_color_stop_rgb(0, 0.26, 0.32, 0.50)
face.add_color_stop_rgb(1, 0.10, 0.13, 0.26)
c.arc(cx, cy, R2 - 3, 0, 2*math.pi); c.set_source(face); c.fill()
# 8 locking bolts on the ring
for k in range(8):
    a = k * math.pi / 4 + math.pi / 8
    x, y = cx + math.cos(a) * (R1 + R2) / 2, cy + math.sin(a) * (R1 + R2) / 2
    bg = cairo.RadialGradient(x - 6, y - 6, 2, x, y, 17)
    bg.add_color_stop_rgb(0, 0.98, 0.98, 1.0); bg.add_color_stop_rgb(1, 0.45, 0.49, 0.58)
    c.arc(x, y, 16, 0, 2*math.pi); c.set_source(bg); c.fill()
# dial ticks
c.set_source_rgba(0.80, 0.85, 0.95, 0.55)
for k in range(48):
    a = k * 2 * math.pi / 48
    r0 = R2 - 34 if k % 4 == 0 else R2 - 24
    c.set_line_width(5 if k % 4 == 0 else 3)
    c.move_to(cx + math.cos(a) * r0, cy + math.sin(a) * r0)
    c.line_to(cx + math.cos(a) * (R2 - 12), cy + math.sin(a) * (R2 - 12))
    c.stroke()
# center hub
hub = cairo.RadialGradient(cx - 30, cy - 40, 10, cx, cy, 120)
hub.add_color_stop_rgb(0, 0.95, 0.96, 0.99); hub.add_color_stop_rgb(1, 0.55, 0.60, 0.70)
c.arc(cx, cy, 118, 0, 2*math.pi); c.set_source(hub); c.fill()
c.arc(cx, cy, 118, 0, 2*math.pi); c.set_line_width(4); c.set_source_rgba(0, 0, 0, 0.25); c.stroke()
# amber keyhole
amber = cairo.LinearGradient(0, cy - 70, 0, cy + 80)
amber.add_color_stop_rgb(0, 1.0, 0.78, 0.30); amber.add_color_stop_rgb(1, 0.93, 0.52, 0.10)
c.new_path()
c.arc(cx, cy - 22, 36, 0, 2*math.pi)
c.move_to(cx - 22, cy); c.line_to(cx + 22, cy); c.line_to(cx + 34, cy + 72); c.line_to(cx - 34, cy + 72); c.close_path()
c.set_fill_rule(cairo.FILL_RULE_WINDING)
c.set_source(amber); c.fill()
surf.write_to_png(sys.argv[1])
