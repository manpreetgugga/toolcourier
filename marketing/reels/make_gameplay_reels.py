"""Finish the gameplay reels recorded by tools/record_reel.gd.

    python make_gameplay_reels.py delivery     # out/reel1_delivery.mp4 + cover

Input: capture/<name>/f%08d.png (1080x1920), f.wav, markers.json.
Adds text labels inside Instagram's safe area, an end card with the icon,
and the game's own audio (faded out over the end card), with an optional
music track from audio/music laid under it all (spec "music": (wav, gain)),
so the music runs on across the cuts.
"""
import json
import subprocess
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
OUT = HERE / "out"
NUNITO = str(ROOT / "fonts" / "Nunito.ttf")
ICON = ROOT / "docs" / "store" / "icon_512.png"

W, H, FPS = 1080, 1920, 30
SAFE_TOP, SAFE_BOT = 250, H - 450
CREAM = (255, 241, 220)
INK = (58, 53, 80)
MUTED = (96, 90, 118)
ACCENT = (242, 165, 65)

END_LEN = 3.0      # end card seconds
FADE = 0.45        # gameplay -> end card crossfade

# name: (labels [(start, end, text, size[, "top"/"bottom"[, fade s]])], cover
# time). A label with a fade time fades in and out that fast, without rising.
REELS = {
    "delivery": dict(
        out="reel1_delivery",
        capture="delivery3",
        labels=[
            (0.35, 4.2, "One tiny delivery", 92),
            (4.7, 10.7, "No timers. No lives.\nJust calm.", 72),
            (11.1, 14.6, "Delivered.", 92),
        ],
        cover=13.6,
        cover_label="One tiny delivery",
    ),
    "solve": dict(
        out="reel3_solve",
        zoom=1.3,
        labels=[
            (0.4, 3.4, "Where does the parcel\ngo first?", 76),
            (3.5, 7.2, "Did you get it?", 64, "bottom"),
            (7.5, 9.6, "Delivered.", 92),
        ],
        cover=3.0,
        cover_label="Can you solve it?",
    ),
    "worlds": dict(
        out="reel4_worlds",
        zoom=1.25,
        segments=[(0, 91), (92, 183), (184, 275), (276, 367), (368, 459), (460, 551), (552, 644)],
        xfade=10,
        labels=[(0.2, 18.9, '7 tiny worlds\nto unwind in', 84),
            (0.25, 2.55, '1. Meadow', 64, 'bottom'),
            (2.95, 5.25, '2. Harbour', 64, 'bottom'),
            (5.65, 7.95, '3. Old Town', 64, 'bottom'),
            (8.35, 10.65, '4. Orchard', 64, 'bottom'),
            (11.05, 13.35, '5. Blossom Valley', 64, 'bottom'),
            (13.75, 16.05, '6. Sunflower Fields', 64, 'bottom'),
            (16.45, 18.75, '7. Frost Peaks', 64, 'bottom')],
        cover=9.0,
        cover_label="7 tiny worlds",
    ),
    "asmr": dict(
        out="reel2_sound_on",
        segments=[(90, 246), (456, 585), (1032, 1158), (1434, 1597)],
        xfade=8,
        labels=[
            (0.2, 3.2, "Sound on.", 92),
            (3.4, 17.6, "Tap. Slide. Click. Deliver.", 60, "bottom"),
        ],
        cover=1.5,
        cover_label="Sound on.",
    ),
    # World 4 "Damson Dell" boards, then World 7 "Kettle Pond Loop" ice;
    # the first label starts before frame 0 so it is fully visible at once.
    "boards": dict(
        out="reel5_boards_break",
        segments=[(25, 133), (181, 365)],
        xfade=8,
        labels=[
            (-1.0, 3.2, "Every step\nbreaks the bridge", 84),
            (3.55, 5.7, "The ice breaks too", 76),
            (6.9, 9.1, "Delivered.", 92),
        ],
        cover=0.6,
        cover_label="Every step\nbreaks the bridge",
    ),
    # One trick per world (record_reel.gd "seven"), hard cuts on the motion,
    # one music track under the game sounds.
    "seven": dict(
        out="reel7_seven_worlds",
        segments=[(4, 44), (88, 126), (148, 182), (210, 270), (326, 358),
                  (392, 430), (474, 512), (538, 625)],
        music=("audio/music/world_1.wav", 0.5),
        labels=[
            (-1.0, 3.0, "7 worlds.\nWait for the last one.", 80),
            (0.0, 1.33, "1 · Meadow", 60, "bottom", 0.1),
            (1.33, 2.6, "2 · Harbour", 60, "bottom", 0.1),
            (2.6, 3.73, "3 · Old Town", 60, "bottom", 0.1),
            (3.73, 5.73, "4 · Orchard", 60, "bottom", 0.1),
            (5.73, 6.8, "5 · Blossom Valley", 60, "bottom", 0.1),
            (6.8, 8.07, "6 · Sunflower Fields", 60, "bottom", 0.1),
            (8.07, 11.93, "7 · Frost Peaks", 60, "bottom", 0.1),
            (9.93, 12.03, "Delivered.", 92),
        ],
        cover=7.4,
        cover_label="7 worlds",
    ),
}

def clamp(x, a=0.0, b=1.0):
    return max(a, min(b, x))


def ease_out(u):
    u = clamp(u)
    return 1 - (1 - u) ** 3


_fonts = {}


def font(size, weight=800):
    key = (size, weight)
    if key not in _fonts:
        f = ImageFont.truetype(NUNITO, size)
        try:
            f.set_variation_by_axes([weight])
        except Exception:
            pass
        _fonts[key] = f
    return _fonts[key]


def label_image(text, size):
    """Cream pill with ink text, transparent around it."""
    f = font(size)
    probe = ImageDraw.Draw(Image.new("RGBA", (1, 1)))
    box = probe.multiline_textbbox((0, 0), text, font=f, align="center", spacing=size * 0.18)
    tw, th = int(box[2] - box[0]), int(box[3] - box[1])
    px, py = int(size * 0.6), int(size * 0.42)
    img = Image.new("RGBA", (tw + 2 * px, th + 2 * py + 12), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    r = min(int(size * 0.55), (th + 2 * py) // 2)
    d.rounded_rectangle((0, 10, img.width - 1, img.height - 1), r, fill=(0, 0, 0, 45))  # soft drop
    d.rounded_rectangle((0, 0, img.width - 1, img.height - 13), r, fill=CREAM + (240,))
    d.multiline_text((px - box[0], py - box[1]), text, font=f, fill=INK, align="center",
                     spacing=size * 0.18)
    return img


def place_label(frame, img, t_in, t, t_out, pos="top", fade=None):
    """Fade + rise in, fade out, centred just below the safe top (or above
    the safe bottom). With a fade time: a plain fade that fast, no rise."""
    if fade:
        a_in = 1.0
        a = min(clamp((t - t_in) / fade), clamp((t_out - t) / fade))
    else:
        a_in = ease_out((t - t_in) / 0.35)
        a = min(a_in, clamp((t_out - t) / 0.3))
    if a <= 0:
        return
    rise = int((1 - a_in) * 40)
    y = (SAFE_TOP + 60 if pos == "top" else SAFE_BOT - 10 - img.height) + rise
    x = (W - img.width) // 2
    if a < 1:
        img = img.copy()
        img.putalpha(img.getchannel("A").point(lambda v: int(v * a)))
    frame.alpha_composite(img, (x, y))


def end_card():
    card = Image.new("RGBA", (W, H), CREAM + (255,))
    d = ImageDraw.Draw(card)
    icon = Image.open(ICON).convert("RGBA").resize((380, 380), Image.LANCZOS)
    mask = Image.new("L", icon.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, 379, 379), 84, fill=255)
    icon.putalpha(mask)
    cy = 700
    card.alpha_composite(icon, ((W - 380) // 2, cy - 190))

    def centred(text, y, size, fill, weight=800):
        f = font(size, weight)
        w = d.textlength(text, font=f)
        d.text(((W - w) / 2, y), text, font=f, fill=fill)

    centred("Tiny Courier", cy + 240, 104, INK)
    centred("A cozy puzzle game", cy + 375, 58, MUTED, 600)
    # Play pill
    f = font(58)
    txt = "Free on Google Play"
    tw = d.textlength(txt, font=f)
    bw, bh = int(tw + 110), 120
    bx, by = (W - bw) // 2, cy + 500
    d.rounded_rectangle((bx, by, bx + bw, by + bh), bh // 2, fill=ACCENT)
    d.text(((W - tw) / 2, by + 22), txt, font=f, fill=INK)
    return card


def zoomed(img, z):
    """Centre crop by z (>1 moves in), scaled back to full size."""
    if z <= 1.0:
        return img
    cw, ch = int(W / z), int(H / z)
    x, y = (W - cw) // 2, (H - ch) // 2
    return img.crop((x, y, x + cw, y + ch)).resize((W, H), Image.LANCZOS)


def plan_frames(spec, n):
    """[(src_a, src_b or None, blend)] for each output frame, from the
    spec's segments (frame ranges in the capture) with crossfades."""
    segs = spec.get("segments") or [(0, n)]
    xf = spec.get("xfade", 0)
    out = []
    for k, (f0, f1) in enumerate(segs):
        frames = list(range(f0, min(f1, n)))
        if k == 0 or xf == 0:
            out += [(f, None, 0.0) for f in frames]
            continue
        tail = out[-xf:]
        del out[-xf:]
        for j in range(xf):
            out.append((tail[j][0], frames[j], (j + 1) / (xf + 1)))
        out += [(f, None, 0.0) for f in frames[xf:]]
    return out


def audio_filter(spec, n, dur):
    segs = spec.get("segments") or [(0, n)]
    xf = spec.get("xfade", 0) / FPS
    parts, chain = [], ""
    for k, (f0, f1) in enumerate(segs):
        parts.append(f"[1:a]atrim=start={f0 / FPS:.4f}:end={min(f1, n) / FPS:.4f},asetpts=PTS-STARTPTS[s{k}]")
    cur = "s0"
    for k in range(1, len(segs)):
        nxt = f"x{k}"
        if xf > 0:
            parts.append(f"[{cur}][s{k}]acrossfade=d={xf:.4f}:c1=tri:c2=tri[{nxt}]")
        else:
            parts.append(f"[{cur}][s{k}]concat=n=2:v=0:a=1[{nxt}]")
        cur = nxt
    fades = f"afade=t=in:d=0.15,afade=t=out:st={dur - 2.2:.3f}:d=2.2[a]"
    if "music" in spec:
        gain = spec["music"][1]
        parts.append(f"[{cur}]apad,atrim=0:{dur:.3f}[g]")
        parts.append(f"[2:a]atrim=0:{dur:.3f},asetpts=PTS-STARTPTS,volume={gain}[m]")
        parts.append(f"[g][m]amix=inputs=2:duration=first:normalize=0,{fades}")
    else:
        parts.append(f"[{cur}]apad,atrim=0:{dur:.3f},{fades}")
    return ";".join(parts)


def render(name):
    spec = REELS[name]
    cap = HERE / "capture" / spec.get("capture", name)
    meta = json.loads((cap / "markers.json").read_text())
    n = meta["frames"]
    z = spec.get("zoom", 1.0)
    labels = [(l[0], l[1], label_image(l[2], l[3]), l[4] if len(l) > 4 else "top",
               l[5] if len(l) > 5 else None) for l in spec["labels"]]
    music = ["-i", str(ROOT / spec["music"][0])] if "music" in spec else []
    card = end_card()
    plan = plan_frames(spec, n)
    g = len(plan)
    total = g + int(END_LEN * FPS)
    OUT.mkdir(exist_ok=True)
    out = OUT / (spec["out"] + ".mp4")
    dur = total / FPS
    ff = subprocess.Popen([
        "ffmpeg", "-y", "-loglevel", "error",
        "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-",
        "-i", str(cap / "f.wav"), *music,
        "-filter_complex", audio_filter(spec, n, dur),
        "-map", "0:v", "-map", "[a]",
        "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "18", "-preset", "medium",
        "-profile:v", "high", "-movflags", "+faststart",
        "-c:a", "aac", "-b:a", "192k", "-ar", "48000",
        str(out)], stdin=subprocess.PIPE)
    load = lambda f: zoomed(Image.open(cap / f"f{f:08d}.png").convert("RGBA"), z)
    fade_from = g - int(FADE * FPS)
    for i in range(total):
        t = i / FPS
        if i < g:
            a, b, w = plan[i]
            frame = load(a)
            if b is not None:
                frame = Image.blend(frame, load(b), w)
            for t0, t1, img, pos, fade in labels:
                place_label(frame, img, t0, t, t1, pos, fade)
            if i >= fade_from:
                frame = Image.blend(frame, card, ease_out((i - fade_from) / (FADE * FPS)))
        else:
            frame = card
        ff.stdin.write(frame.convert("RGB").tobytes())
    ff.stdin.close()
    ff.wait()
    print("wrote", out, f"{dur:.1f}s")

    # cover: a gameplay frame with the title, as the grid thumbnail
    ci = plan[min(g - 1, int(spec["cover"] * FPS))][0]
    cover = load(ci)
    place_label(cover, label_image(spec["cover_label"], 92), -10, 0, 10)
    cover.convert("RGB").save(OUT / (spec["out"] + "-cover.png"))
    print("wrote", OUT / (spec["out"] + "-cover.png"))


if __name__ == "__main__":
    for name in sys.argv[1:] or REELS:
        render(name)
