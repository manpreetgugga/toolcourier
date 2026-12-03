"""reel10 "subscribe + install" promo: a montage of existing full-size
captures (boards, seven, aiworlds), then a Subscribe beat over the delivery
confetti, then an animated end card with an "Install on Google Play" button.

Juice (disciplines:game-feel): eased pop-ins with overshoot (ease_back),
squash & stretch on the button presses, a tap ripple, a small sparkle burst
when Subscribe flips to Subscribed, a slow pulse on the Install button.
No screen shake / hit-stop (calm game). pixelfx not used (pixel art clashes
with the clay 3D look).

    python make_promo_reel.py                      # -> out/reel10_subscribe_install.mp4
    python make_promo_reel.py --out DIR --name N   # e.g. a preview elsewhere
"""
import argparse
import math
import re
import subprocess
from pathlib import Path

from PIL import Image, ImageDraw

import make_gameplay_reels as m
from make_gameplay_reels import W, H, FPS, CREAM, INK, MUTED, ACCENT, clamp, ease_out, font

HERE = Path(__file__).resolve().parent
CAP = HERE / "capture"
SFX = m.ROOT / "audio" / "sfx"
MUSIC = m.ROOT / "audio" / "music" / "world_1.wav"
MUSIC_GAIN = 0.5
LUFS = -14.0
RED = (230, 52, 52)
GREY = (120, 116, 132)
PINK = (244, 150, 170)

# (capture, first frame, end frame): hard cuts, proven in reel5/7/8
SEGMENTS = [
    ("boards", 25, 73),      # board shakes + falls from frame 0 (hook)
    ("seven", 4, 44),        # Meadow slider
    ("aiworlds", 91, 125),   # Harbour lift
    ("seven", 148, 182),     # Old Town turntable
    ("aiworlds", 348, 400),  # Sunflower Fields spring
    ("seven", 474, 512),     # Frost Peaks ice
    ("seven", 538, 625),     # last delivery + confetti
]
LABELS = [
    (-1.0, 1.55, "One tiny courier.\n460 puzzles.", 80),
    (1.75, 4.1, "7 cozy worlds", 84),
    (4.25, 6.9, "Calm, cute\nand free", 84),
    (7.15, 8.35, "Delivered.", 92),
]
SUB_T = 8.45          # Subscribe beat starts (over the confetti)
SUB_PRESS = 1.0       # seconds after SUB_T: tap, flips to Subscribed
END_LEN = 3.6
CARD_PRESS = 1.5      # seconds into the end card: tap on Install


def ease_back(u, s=1.7):
    u = clamp(u) - 1
    return 1 + u * u * ((s + 1) * u + s)


def press_scale(dt):
    """Squash on the tap, spring back with overshoot (x, y)."""
    if dt < 0:
        return 1.0, 1.0
    if dt < 0.07:
        k = dt / 0.07
        return 1 + 0.08 * k, 1 - 0.12 * k
    u = clamp((dt - 0.07) / 0.3)
    e = ease_back(u, 2.2)
    return 1.08 - 0.08 * e, 0.88 + 0.12 * e


def pill_img(text, size, fill, ink, padx=70, h=None, check=False, play=False):
    f = font(size)
    d0 = ImageDraw.Draw(Image.new("RGBA", (1, 1)))
    tw = d0.textlength(text, font=f)
    extra = int(size * 1.1) if (check or play) else 0
    h = h or int(size * 2.2)
    w = int(tw + extra + 2 * padx)
    img = Image.new("RGBA", (w, h + 14), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((0, 12, w - 1, h + 13), h // 2, fill=(0, 0, 0, 55))
    d.rounded_rectangle((0, 0, w - 1, h - 1), h // 2, fill=fill + (255,))
    x = padx
    cy = h / 2
    if play:   # a plain triangle in the ink colour (not the Play logo)
        s = size * 0.42
        d.polygon([(x, cy - s), (x, cy + s), (x + s * 1.6, cy)], fill=ink)
        x += extra
    if check:
        s = size * 0.36
        d.line([(x, cy), (x + s * 0.8, cy + s * 0.8), (x + s * 2.0, cy - s * 0.8)],
               fill=ink, width=max(6, size // 7), joint="curve")
        x += extra
    box = d.textbbox((0, 0), text, font=f)
    d.text((x - box[0], cy - (box[1] + box[3]) / 2), text, font=f, fill=ink)
    return img


def text_img(text, size, fill, weight=800):
    f = font(size, weight)
    d0 = ImageDraw.Draw(Image.new("RGBA", (1, 1)))
    box = d0.textbbox((0, 0), text, font=f)
    img = Image.new("RGBA", (box[2] - box[0] + 8, box[3] - box[1] + 8), (0, 0, 0, 0))
    ImageDraw.Draw(img).text((4 - box[0], 4 - box[1]), text, font=f, fill=fill)
    return img


def put(frame, img, cx, cy, sx=1.0, sy=1.0, a=1.0):
    if a <= 0 or sx <= 0.01 or sy <= 0.01:
        return
    if (sx, sy) != (1.0, 1.0):
        img = img.resize((max(1, int(img.width * sx)), max(1, int(img.height * sy))), Image.BICUBIC)
    if a < 1:
        img = img.copy()
        img.putalpha(img.getchannel("A").point(lambda v: int(v * a)))
    frame.alpha_composite(img, (int(cx - img.width / 2), int(cy - img.height / 2)))


def ripple(frame, cx, cy, dt):
    """Expanding ring where the 'finger' taps."""
    if dt < 0 or dt > 0.5:
        return
    u = dt / 0.5
    r = 30 + 110 * ease_out(u)
    a = int(200 * (1 - u))
    lay = Image.new("RGBA", frame.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(lay)
    d.ellipse((cx - r, cy - r, cx + r, cy + r), outline=(255, 255, 255, a), width=10)
    if dt < 0.18:
        rr = 34
        d.ellipse((cx - rr, cy - rr, cx + rr, cy + rr), fill=(255, 255, 255, int(150 * (1 - dt / 0.18))))
    frame.alpha_composite(lay)


def star(d, cx, cy, r, fill):
    pts = []
    for k in range(8):
        ang = k * math.pi / 4 - math.pi / 2
        rr = r if k % 2 == 0 else r * 0.38
        pts.append((cx + rr * math.cos(ang), cy + rr * math.sin(ang)))
    d.polygon(pts, fill=fill)


def sparkles(frame, cx, cy, dt, n=12, spread=160, rx=330, ry=95):
    """Stars burst outward from the button's rim (rx, ry), never over its text."""
    if dt < 0 or dt > 0.8:
        return
    u = dt / 0.8
    lay = Image.new("RGBA", frame.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(lay)
    cols = [ACCENT, CREAM, PINK, (255, 214, 102)]
    for k in range(n):
        ang = k * 2 * math.pi / n + 0.3 * (k % 3)
        dist = spread * (0.5 + 0.5 * ((k * 7) % 5) / 4) * ease_out(u)
        r = (28 - 4 * (k % 3)) * (1 - u * u)
        a = int(255 * (1 - u ** 3))
        ca, sa = math.cos(ang), math.sin(ang)
        star(d, cx + (rx + dist) * ca, cy + (ry + dist * 0.8) * sa, r, cols[k % 4] + (a,))
    frame.alpha_composite(lay)


def dim(frame, a):
    if a > 0:
        frame.alpha_composite(Image.new("RGBA", frame.size, (40, 34, 60, int(110 * a))))


class Assets:
    def __init__(self):
        self.ask = m.label_image("Want more tiny puzzles?", 72)
        self.sub = pill_img("SUBSCRIBE", 76, RED, (255, 255, 255), padx=90, h=170)
        self.subbed = pill_img("SUBSCRIBED", 76, GREY, (255, 255, 255), padx=70, h=170, check=True)
        self.handle = m.label_image("@KapstnStudios", 54)
        icon = Image.open(m.ICON).convert("RGBA").resize((360, 360), Image.LANCZOS)
        mask = Image.new("L", icon.size, 0)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, 359, 359), 80, fill=255)
        icon.putalpha(mask)
        self.icon = icon
        self.title = text_img("Tiny Courier", 104, INK)
        self.tag = text_img("A cozy clay puzzle game", 54, MUTED, 600)
        self.install = pill_img("Install on Google Play", 62, ACCENT, INK, padx=64, h=150, play=True)
        self.free = text_img("Free  ·  460 levels  ·  7 worlds", 46, MUTED, 600)
        self.card_sub = pill_img("Subscribe  @KapstnStudios", 46, RED, (255, 255, 255), padx=48, h=104)


def subscribe_beat(frame, A, t):
    dt = t - SUB_T
    if dt < 0:
        return
    dim(frame, ease_out(dt / 0.25))
    # question pill drops in from above
    a = ease_out(dt / 0.3)
    put(frame, A.ask, W / 2, 640 - 40 * (1 - a), a=a)
    # button pops in (squash from nothing, overshoot), then pressed
    u = clamp((dt - 0.15) / 0.38)
    s = ease_back(u)
    pdt = dt - SUB_PRESS
    px, py = press_scale(pdt)
    img = A.sub if pdt < 0.07 else A.subbed
    cy = 960
    put(frame, img, W / 2, cy, s * px, s * py)
    sparkles(frame, W / 2, cy, pdt - 0.07)
    ripple(frame, W / 2 + 140, cy + 20, pdt + 0.06)
    # handle fades up under the button
    a2 = ease_out((dt - 0.5) / 0.35)
    put(frame, A.handle, W / 2, 1160 + 30 * (1 - a2), a=a2)


def end_frame(A, ct):
    card = Image.new("RGBA", (W, H), CREAM + (255,))
    cy = 600
    # icon: squash-pop in
    u = clamp(ct / 0.42)
    s = ease_back(u, 2.0)
    sq = 1 + 0.12 * math.sin(clamp(ct / 0.5) * math.pi) * (1 - u)
    put(card, A.icon, W / 2, cy, s * sq, s / sq)
    a = ease_out((ct - 0.2) / 0.35)
    put(card, A.title, W / 2, cy + 280 + 30 * (1 - a), a=a)
    a = ease_out((ct - 0.32) / 0.35)
    put(card, A.tag, W / 2, cy + 370 + 30 * (1 - a), a=a)
    # install button: pop, slow pulse, then a tap
    u = clamp((ct - 0.45) / 0.4)
    s = ease_back(u)
    pulse = 1 + 0.035 * math.sin((ct - 0.85) * 2 * math.pi / 1.1) if ct > 0.85 else 1.0
    px, py = press_scale(ct - CARD_PRESS)
    by = cy + 540
    put(card, A.install, W / 2, by, s * pulse * px, s * pulse * py)
    ripple(card, W / 2 + 180, by + 15, ct - CARD_PRESS + 0.06)
    sparkles(card, W / 2, by, ct - CARD_PRESS - 0.07, n=10, rx=390, ry=85)
    a = ease_out((ct - 0.75) / 0.35)
    put(card, A.free, W / 2, by + 135, a=a)
    a = ease_out((ct - 0.95) / 0.35)
    put(card, A.card_sub, W / 2, by + 255 + 30 * (1 - a), a=a)
    return card


SFX_HITS = [  # (time, file, gain)
    (SUB_T + 0.15, "tap.wav", 0.7),
    (SUB_T + SUB_PRESS, "ui_click.wav", 1.0),
    (SUB_T + SUB_PRESS + 0.07, "pickup.wav", 0.8),
]


def audio_graph(dur, g_dur):
    caps = sorted({c for c, _, _ in SEGMENTS})
    inputs = [str(CAP / c / "f.wav") for c in caps] + [str(MUSIC)]
    sfx = list(SFX_HITS) + [
        (g_dur, "snap.wav", 0.6),
        (g_dur + CARD_PRESS, "ui_click.wav", 1.0),
        (g_dur + CARD_PRESS + 0.07, "level_complete.wav", 0.5),
    ]
    inputs += [str(SFX / f) for _, f, _ in sfx]
    parts, names = [], []
    for k, (c, a, b) in enumerate(SEGMENTS):
        i = 1 + caps.index(c)
        parts.append(f"[{i}:a]atrim=start={a / FPS:.4f}:end={b / FPS:.4f},asetpts=PTS-STARTPTS,"
                     f"aresample=44100,aformat=channel_layouts=stereo[p{k}]")
        names.append(f"[p{k}]")
    parts.append("".join(names) + f"concat=n={len(names)}:v=0:a=1,apad,atrim=0:{dur:.3f}[g]")
    mi = 1 + len(caps)
    parts.append(f"[{mi}:a]atrim=0:{dur:.3f},asetpts=PTS-STARTPTS,aresample=44100,"
                 f"aformat=channel_layouts=stereo,volume={MUSIC_GAIN}[mu]")
    mix = ["[g]", "[mu]"]
    for k, (t, _, gain) in enumerate(sfx):
        si = mi + 1 + k
        ms = int(t * 1000)
        parts.append(f"[{si}:a]aresample=44100,aformat=channel_layouts=stereo,volume={gain},"
                     f"adelay={ms}|{ms}[s{k}]")
        mix.append(f"[s{k}]")
    parts.append("".join(mix) + f"amix=inputs={len(mix)}:duration=first:normalize=0,"
                 f"afade=t=in:d=0.1,afade=t=out:st={dur - 1.2:.3f}:d=1.2")
    return inputs, ";".join(parts)


def measure(inputs, graph):
    cmd = ["ffmpeg", "-hide_banner", "-nostats", "-f", "lavfi", "-i", "anullsrc=r=44100:cl=stereo"]
    for f in inputs:
        cmd += ["-i", f]
    cmd += ["-filter_complex", graph + ",aresample=48000,ebur128=peak=true:framelog=quiet[a]",
            "-map", "[a]", "-f", "null", "-"]
    run = subprocess.run(cmd, capture_output=True, text=True, check=True)
    s = run.stderr[run.stderr.rindex("Summary:"):]
    return (float(re.search(r"I:\s+(-?[\d.]+) LUFS", s).group(1)),
            float(re.search(r"Peak:\s+(-?[\d.]+) dBFS", s).group(1)))


def levelled(inputs, graph):
    """Same as reel9: fixed gain, limiter at -2.6 dBFS, measured trim."""
    i0, _ = measure(inputs, graph)
    graph += f",volume={LUFS - i0 + 0.5:.2f}dB,alimiter=limit=0.74:attack=2:release=60:level=false"
    i1, _ = measure(inputs, graph)
    graph += f",volume={LUFS - i1:.2f}dB"
    i2, tp = measure(inputs, graph)
    return graph + "[a]", i2, tp


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(HERE / "out"))
    ap.add_argument("--name", default="reel10_subscribe_install")
    args = ap.parse_args()
    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    plan = [(c, f) for c, a, b in SEGMENTS for f in range(a, b)]
    g = len(plan)
    total = g + int(END_LEN * FPS)
    dur, g_dur = total / FPS, g / FPS
    inputs, graph = audio_graph(dur, g_dur)
    graph, lufs, tp = levelled(inputs, graph)
    out = out_dir / f"{args.name}.mp4"
    cmd = ["ffmpeg", "-y", "-loglevel", "error", "-f", "lavfi", "-i", "anullsrc=r=44100:cl=stereo",
           "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-"]
    # the video pipe is input 1, so shift the audio input indices by one
    for f in inputs:
        cmd += ["-i", f]
    graph = re.sub(r"\[(\d+):a\]", lambda mm: f"[{int(mm.group(1)) + 1 if int(mm.group(1)) > 0 else 0}:a]", graph)
    cmd += ["-filter_complex", graph, "-map", "1:v", "-map", "[a]",
            "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "18", "-preset", "slow",
            "-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-movflags", "+faststart", str(out)]
    ff = subprocess.Popen(cmd, stdin=subprocess.PIPE)
    labels = [(l[0], l[1], m.label_image(l[2], l[3])) for l in LABELS]
    A = Assets()

    def load(c, f):
        img = Image.open(CAP / c / f"f{f:08d}.png").convert("RGBA")
        return img if img.size == (W, H) else img.resize((W, H), Image.LANCZOS)

    fade_from = g - int(m.FADE * FPS)
    cover = None
    for i in range(total):
        t = i / FPS
        if i < g:
            frame = load(*plan[i])
            for t0, t1, img in labels:
                m.place_label(frame, img, t0, t, t1)
            subscribe_beat(frame, A, t)
            if i >= fade_from:
                frame = Image.blend(frame, Image.new("RGBA", (W, H), CREAM + (255,)),
                                    ease_out((i - fade_from) / (m.FADE * FPS)))
        else:
            frame = end_frame(A, t - g_dur)
        if i == int(SUB_T * FPS + 0.6 * FPS):
            cover = frame.copy()
        ff.stdin.write(frame.convert("RGB").tobytes())
    ff.stdin.close()
    ff.wait()
    cover.convert("RGB").save(out_dir / f"{args.name}-cover.png")
    print("wrote", out, f"{dur:.2f}s,", g, "gameplay frames;", f"{lufs} LUFS / {tp} dBTP")


if __name__ == "__main__":
    main()
