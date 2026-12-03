"""Google Play preview video (landscape 1920x1080, ~28 s) from the captures
of record_play_video.gd: capture/play_wide (landscape, no HUD) and
capture/play_hud (portrait, the real HUD).

    python make_play_video.py          # -> out/play_preview_landscape.mp4 (+ -cover.png, .txt)
    python make_play_video.py --lo     # preview from the *_lo captures at 960x540

Play's rules for the preview video (support.google.com/googleplay/android-developer/answer/9866151):
only the first 30 s autoplays, muted, so gameplay starts on frame 0, the text
carries the story and everything (end card too) is over before 30 s. No
"Download now / Install now / Play now", no "Best / #1 / Top / New / Free",
no fingers. Copy matches the store listing (460 levels, 7 worlds, no timers,
no lives, offline).

Layout: the subject sits right of centre (record_play_video.gd shifts the
camera), the text goes on the left in the reels' cream pills. The HUD part
shows the portrait screen as a rounded card over a blurred, tinted copy of
itself, so no black bars.

Juice (disciplines:game-feel): pills fade and rise in (ease out), the phone
card and the end card's icon pop in with a small overshoot (ease back), no
shake or flashes of our own (calm game). pixelfx not used (pixel art clashes
with the clay 3D look).
"""
import argparse
import json
import re
import subprocess
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

import make_gameplay_reels as m
from make_gameplay_reels import CREAM, INK, MUTED, clamp, ease_out, font
from make_promo_reel import ease_back, measure

HERE = Path(__file__).resolve().parent
CAP = HERE / "capture"
MUSIC = m.ROOT / "audio" / "music" / "world_1.wav"
MUSIC_GAIN = 0.5
LUFS = -14.0
FPS = 30
END_LEN = 2.0      # end card seconds (all of it inside the 30 s autoplay)
XF = 8             # crossfade frames into and out of the HUD part

# Copy. Opening: two pills; tricks: one per clip at the bottom left, and the
# header over the first clips; HUD: two pills; finale: "Delivered.".
OPEN_LABELS = ["Tap to walk", "Deliver every\nparcel"]
HEADER = "7 worlds\n460 puzzles"
TRICK_NAMES = ["Lifts", "Turntables", "Boards that break", "Springs", "Thin ice"]
HUD_LABELS = ["No timers.\nNo lives.", "Earn up to\n3 stars"]
TAGLINE = "A calm clay puzzle game"


def frames_at(markers, kind):
    return [round(x["t"] * FPS) for x in markers if x["kind"] == kind]


def cut_list(wide, hud):
    """[(capture, first, end)] in play order, from the markers."""
    mw, mh = wide["markers"], hud["markers"]
    shot = frames_at(mw, "shot")[0]
    first_drop = frames_at(mw, "first_drop")[0]
    clips, dones = frames_at(mw, "clip"), frames_at(mw, "trick_done")
    tricks = [x.get("trick") for x in mw if x["kind"] == "clip"]
    cuts = [("wide", shot + 2, first_drop + 27)]
    for c, d, trick in zip(clips, dones, tricks):
        # From the still frame before the move to 1 s after it (each label
        # stays up about 2 s; record_reel.gd waits 1 s after the move).
        cuts.append(("wide", c + 1, d + 30))
    # The phone screen: the last moves of Willow Ford, the delivery and the
    # game's own "Delivered!" card with its stars (the video ends on it).
    done = frames_at(mh, "completed")[0]
    cuts.append(("hud", done - 77, min(done + 83, hud["frames"] - 1)))
    return cuts


class Video:
    def __init__(self, lo):
        self.lo = lo
        self.s = 0.5 if lo else 1.0
        self.W, self.H = (960, 540) if lo else (1920, 1080)
        suffix = "_lo" if lo else ""
        self.dirs = {"wide": CAP / f"play_wide{suffix}", "hud": CAP / f"play_hud{suffix}"}
        self.meta = {k: json.loads((d / "markers.json").read_text()) for k, d in self.dirs.items()}
        self.cuts = cut_list(self.meta["wide"], self.meta["hud"])
        # Output timeline: [(cut index, frame in capture)], with a crossfade
        # (XF frames) on each side of the HUD part, hard cuts elsewhere.
        self.plan = []           # per output frame: [(weight, cut, src frame)]
        self.starts = []         # output frame where each cut starts
        for k, (cap, a, b) in enumerate(self.cuts):
            frames = list(range(a, b))
            blend = k > 0 and (cap == "hud" or self.cuts[k - 1][0] == "hud")
            if blend:
                start = len(self.plan) - XF
                for j in range(XF):
                    w = (j + 1) / (XF + 1)
                    prev = self.plan[start + j]
                    self.plan[start + j] = [(wt * (1 - w), c, f) for wt, c, f in prev] + [(w, k, frames[j])]
                self.starts.append(start)
                self.plan += [[(1.0, k, f)] for f in frames[XF:]]
            else:
                self.starts.append(len(self.plan))
                self.plan += [[(1.0, k, f)] for f in frames]
        self.g = len(self.plan)
        self.total = self.g + int(END_LEN * FPS)
        self.labels = self._labels()
        self._cache = {}

    # ---------------------------------------------------------- timeline
    def t_of(self, k, frame=None):
        """Output seconds where cut k starts (or shows capture frame)."""
        a = self.cuts[k][1]
        return (self.starts[k] + ((frame - a) if frame is not None else 0)) / FPS

    def _labels(self):
        """[(t_in, t_out, text, size, slot)]: slot "a" upper left, "b" lower
        left, "c" left middle."""
        n = len(self.cuts)
        hud_k = [k for k, c in enumerate(self.cuts) if c[0] == "hud"][0]
        mw = self.meta["wide"]["markers"]
        pickup = [round(x["t"] * FPS) for x in mw if x["kind"] == "pickup"][0]
        t_open_end = self.t_of(1)
        t_pick = self.t_of(0, pickup)
        out = [
            (-1.0, t_pick + 0.2, OPEN_LABELS[0], 96, "c"),
            (t_pick + 0.35, t_open_end - 0.1, OPEN_LABELS[1], 96, "c"),
            (self.t_of(1) - 0.05, self.t_of(3) + 0.4, HEADER, 96, "a"),
        ]
        for j, name in enumerate(TRICK_NAMES):
            k = 1 + j
            t1 = self.t_of(k + 1) if k + 1 < n else self.g / FPS
            out.append((self.t_of(k) + 0.05, t1 - 0.02, name, 80, "b", 0.12))
        t_h0, t_h1 = self.t_of(hud_k) + XF / FPS * 0.5, self.g / FPS
        done = [round(x["t"] * FPS) for x in self.meta["hud"]["markers"] if x["kind"] == "completed"][0]
        t_card = self.t_of(hud_k, done) + 0.5
        out += [
            (t_h0 + 0.15, t_card - 0.1, HUD_LABELS[0], 96, "c"),
            (t_card + 0.05, t_h1 + 0.3, HUD_LABELS[1], 96, "c"),
        ]
        return [(a, b, m.label_image(text, int(size * self.s)), slot, (rest[0] if rest else None))
                for a, b, text, size, slot, *rest in out]

    # ---------------------------------------------------------- frames
    def load(self, cap, f):
        key = (cap, f)
        if key not in self._cache:
            if len(self._cache) > 24:
                self._cache.clear()
            img = Image.open(self.dirs[cap] / f"f{f:08d}.png").convert("RGBA")
            self._cache[key] = img
        return self._cache[key]

    def wide_frame(self, f):
        img = self.load("wide", f)
        return img if img.size == (self.W, self.H) else img.resize((self.W, self.H), Image.LANCZOS)

    def hud_frame(self, f, local_t):
        """The portrait screen as a rounded card right of centre, over a
        blurred, cream-tinted copy of itself."""
        W, H, s = self.W, self.H, self.s
        src = self.load("hud", f)
        sw, sh = src.size
        cover = max(W / sw, H / sh)
        bg = src.resize((int(sw * cover) + 1, int(sh * cover) + 1), Image.BILINEAR)
        top = (bg.height - H) // 2
        bg = bg.crop((0, top, W, top + H))
        bg = bg.resize((W // 8, H // 8), Image.BILINEAR).filter(ImageFilter.GaussianBlur(3))
        bg = bg.resize((W, H), Image.BILINEAR)
        bg = Image.blend(bg, Image.new("RGBA", (W, H), CREAM + (255,)), 0.35)
        ch = int(H * 0.88)
        cw = int(ch * sw / sh)
        pop = ease_back(local_t / 0.45, 1.4) if local_t < 0.45 else 1.0
        sc = 0.86 + 0.14 * pop
        cw2, ch2 = max(2, int(cw * sc)), max(2, int(ch * sc))
        card = src.resize((cw2, ch2), Image.LANCZOS)
        r = int(46 * s * sc)
        bez = int(12 * s)
        mask = Image.new("L", (cw2, ch2), 0)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, cw2 - 1, ch2 - 1), r, fill=255)
        cx, cy = int(W * 0.63), H // 2
        x, y = cx - cw2 // 2, cy - ch2 // 2
        shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        ImageDraw.Draw(shadow).rounded_rectangle(
            (x - bez, y - bez + int(14 * s), x + cw2 + bez, y + ch2 + bez + int(14 * s)), r + bez, fill=(40, 30, 60, 90))
        shadow = shadow.filter(ImageFilter.GaussianBlur(int(18 * s)))
        bg.alpha_composite(shadow)
        d = ImageDraw.Draw(bg)
        d.rounded_rectangle((x - bez, y - bez, x + cw2 + bez, y + ch2 + bez), r + bez, fill=INK + (255,))
        bg.paste(card, (x, y), mask)
        return bg

    def source(self, k, f, i):
        cap = self.cuts[k][0]
        if cap == "hud":
            return self.hud_frame(f, (i - self.starts[k]) / FPS)
        return self.wide_frame(f)

    def place(self, frame, img, t_in, t, t_out, slot, fade):
        if fade:
            a_in = 1.0
            a = min(clamp((t - t_in) / fade), clamp((t_out - t) / fade))
        else:
            a_in = ease_out((t - t_in) / 0.35)
            a = min(a_in, clamp((t_out - t) / 0.3))
        if a <= 0:
            return
        s = self.s
        rise = int((1 - a_in) * 30 * s)
        x = int(110 * s)
        if slot == "a":
            y = int(90 * s)
        elif slot == "b":
            y = self.H - int(90 * s) - img.height
        else:
            y = (self.H - img.height) // 2
        if a < 1:
            img = img.copy()
            img.putalpha(img.getchannel("A").point(lambda v: int(v * a)))
        frame.alpha_composite(img, (x, y + rise))

    def end_card(self, u, last):
        """Blurred last gameplay frame under cream; icon pops, name and
        tagline rise in. u = seconds into the card."""
        W, H, s = self.W, self.H, self.s
        bg = last.resize((W // 10, H // 10), Image.BILINEAR).filter(ImageFilter.GaussianBlur(2)).resize((W, H), Image.BILINEAR)
        card = Image.blend(bg, Image.new("RGBA", (W, H), CREAM + (255,)), 0.72)
        isz = int(300 * s)
        p = ease_back(u / 0.5, 1.6) if u < 0.5 else 1.0
        sz = max(2, int(isz * (0.6 + 0.4 * p)))
        icon = Image.open(m.ICON).convert("RGBA").resize((sz, sz), Image.LANCZOS)
        mask = Image.new("L", (sz, sz), 0)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, sz - 1, sz - 1), int(sz * 0.22), fill=255)
        icon.putalpha(mask)
        cy = int(H * 0.36)
        card.alpha_composite(icon, ((W - sz) // 2, cy - sz // 2))
        d = ImageDraw.Draw(card)
        for text, size, fill, weight, y0, delay in (
                ("Tiny Courier", int(120 * s), INK, 800, cy + int(190 * s), 0.12),
                (TAGLINE, int(60 * s), MUTED, 600, cy + int(345 * s), 0.24)):
            a = ease_out((u - delay) / 0.4)
            if a <= 0:
                continue
            f = font(size, weight)
            w = d.textlength(text, font=f)
            layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
            ImageDraw.Draw(layer).text(((W - w) / 2, y0 + (1 - a) * 24 * s), text, font=f, fill=fill + (int(255 * a),))
            card.alpha_composite(layer)
        return card

    # ---------------------------------------------------------- audio
    def audio_graph(self, dur):
        """Game sounds cut like the picture (crossfades at the HUD part),
        the music under it all, faded at the end. Input 0 is silence."""
        inputs = [str(self.dirs["wide"] / "f.wav"), str(self.dirs["hud"] / "f.wav"), str(MUSIC)]
        idx = {"wide": 1, "hud": 2}
        parts = []
        for k, (cap, a, b) in enumerate(self.cuts):
            parts.append(f"[{idx[cap]}:a]atrim=start={a / FPS:.4f}:end={b / FPS:.4f},asetpts=PTS-STARTPTS,"
                         f"aresample=44100,aformat=channel_layouts=stereo[p{k}]")
        cur = "p0"
        for k in range(1, len(self.cuts)):
            blend = self.cuts[k][0] == "hud" or self.cuts[k - 1][0] == "hud"
            nxt = f"c{k}"
            if blend:
                parts.append(f"[{cur}][p{k}]acrossfade=d={XF / FPS:.4f}:c1=tri:c2=tri[{nxt}]")
            else:
                parts.append(f"[{cur}][p{k}]concat=n=2:v=0:a=1[{nxt}]")
            cur = nxt
        parts.append(f"[{cur}]apad,atrim=0:{dur:.3f}[g]")
        parts.append(f"[3:a]atrim=0:{dur:.3f},asetpts=PTS-STARTPTS,aresample=44100,"
                     f"aformat=channel_layouts=stereo,volume={MUSIC_GAIN}[mu]")
        parts.append(f"[g][mu]amix=inputs=2:duration=first:normalize=0,"
                     f"afade=t=in:d=0.05,afade=t=out:st={dur - 1.0:.3f}:d=1.0")
        return inputs, ";".join(parts)

    def levelled(self, inputs, graph):
        """As reel9/10: fixed gain, limiter at -2.6 dBFS, measured trim."""
        i0, _ = measure(inputs, graph)
        graph += f",volume={LUFS - i0 + 0.5:.2f}dB,alimiter=limit=0.74:attack=2:release=60:level=false"
        i1, _ = measure(inputs, graph)
        graph += f",volume={LUFS - i1:.2f}dB"
        i2, tp = measure(inputs, graph)
        return graph + "[a]", i2, tp

    # ---------------------------------------------------------- render
    def render(self, out):
        dur = self.total / FPS
        inputs, graph = self.audio_graph(dur)
        graph, lufs, tp = self.levelled(inputs, graph)
        cmd = ["ffmpeg", "-y", "-loglevel", "error", "-f", "lavfi", "-i", "anullsrc=r=44100:cl=stereo",
               "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{self.W}x{self.H}", "-r", str(FPS), "-i", "-"]
        for f in inputs:
            cmd += ["-i", f]
        graph = re.sub(r"\[(\d+):a\]", lambda mm: f"[{int(mm.group(1)) + 1 if int(mm.group(1)) > 0 else 0}:a]", graph)
        cmd += ["-filter_complex", graph, "-map", "1:v", "-map", "[a]",
                "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "16" if not self.lo else "20",
                "-preset", "slow", "-profile:v", "high", "-r", str(FPS),
                "-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-movflags", "+faststart", str(out)]
        ff = subprocess.Popen(cmd, stdin=subprocess.PIPE)
        last = None
        cover = None
        cover_i = int(self.t_of(3) * FPS) + 20
        for i in range(self.total):
            t = i / FPS
            if i < self.g:
                frame = self._blend(self.plan[i], i)
                for t0, t1, img, slot, fade in self.labels:
                    self.place(frame, img, t0, t, t1, slot, fade)
                last = frame
                fade_from = self.g - int(0.35 * FPS)
                if i >= fade_from:
                    frame = Image.blend(frame, self.end_card(0.0, last), ease_out((i - fade_from) / (0.35 * FPS)))
            else:
                frame = self.end_card(t - self.g / FPS, last)
            if i == cover_i:
                cover = frame.copy()
            ff.stdin.write(frame.convert("RGB").tobytes())
        ff.stdin.close()
        ff.wait()
        cover.convert("RGB").save(out.with_name(out.stem + "-cover.png"))
        # YouTube's custom thumbnail: 1280x720, at most 2 MB.
        thumb = out.with_name(out.stem + "-thumbnail.jpg")
        cover.convert("RGB").resize((1280, 720), Image.LANCZOS).save(thumb, quality=90)
        print("wrote", thumb, f"{thumb.stat().st_size / 1e6:.2f} MB")
        print("wrote", out, f"{dur:.2f}s,", self.g, "gameplay frames;", f"{lufs} LUFS / {tp} dBTP")
        for k, (cap, a, b) in enumerate(self.cuts):
            print(f"  cut {k}: {cap} {a}-{b} ({(b - a) / FPS:.2f}s) at {self.t_of(k):.2f}s")

    def _blend(self, parts, i):
        """Weighted mix of the frames in [param parts] (weights sum to 1)."""
        frame, acc = None, 0.0
        for w, k, f in parts:
            img = self.source(k, f, i)
            if frame is None:
                frame, acc = img.copy(), w
            else:
                acc += w
                frame = Image.blend(frame, img, w / acc)
        return frame


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--lo", action="store_true", help="preview from the *_lo captures at 960x540")
    ap.add_argument("--out", default=str(HERE / "out"))
    ap.add_argument("--name", default=None)
    args = ap.parse_args()
    v = Video(args.lo)
    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    name = args.name or ("play_preview_landscape_lo" if args.lo else "play_preview_landscape")
    v.render(out_dir / f"{name}.mp4")


if __name__ == "__main__":
    main()
