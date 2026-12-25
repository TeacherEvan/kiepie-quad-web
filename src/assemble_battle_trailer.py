#!/usr/bin/env python3
"""Assemble the Kiepie Quad battle trailer.

Composes:
  * six Blender-rendered plates (five hero shots + lineup) from the real GLBs
  * the real offline Arena battle capture (Multi-rider staged showcase)
  * a music bed looped from the project's own electric-guitar score
  * audio from the capture + new SFX accents, loudness-normalised to -14 LUFS

Usage:
  python3 src/assemble_battle_trailer.py --capture /path/battle_showdown.avi \
      --out-dir ~/kiepie-highlights-build/final --work /tmp/kq_trailer_work
"""

import argparse
import math
import os
import subprocess
import sys
import wave

import numpy as np
from PIL import Image, ImageDraw, ImageFont

W, H = 1920, 1080
FPS = 30
FONT_B = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
FONT_R = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"
AMBER = (255, 184, 77)
CYAN = (79, 209, 255)
WHITE = (245, 245, 240)


def run(cmd, **kw):
    r = subprocess.run(cmd, capture_output=True, text=True, **kw)
    if r.returncode != 0:
        sys.stderr.write("CMD FAILED: %s\n%s\n%s\n" % (" ".join(map(str, cmd)), r.stdout[-2000:], r.stderr[-2000:]))
        raise SystemExit(1)
    return r.stdout


def cover(path, size=(W, H)):
    im = Image.open(path).convert("RGB")
    return im.resize(size, Image.LANCZOS)


def bottom_gradient(img, start_frac=0.45, max_alpha=225):
    """Darken the bottom of the frame so text always reads."""
    w, h = img.size
    grad = Image.new("L", (1, h), 0)
    px = grad.load()
    y0 = int(h * start_frac)
    for y in range(h):
        if y < y0:
            px[0, y] = 0
        else:
            t = (y - y0) / max(1, h - y0)
            px[0, y] = int(max_alpha * (t ** 1.35))
    grad = grad.resize((w, h))
    black = Image.new("RGB", (w, h), (3, 5, 10))
    return Image.composite(black, img, grad)


def top_chip(img, text, color=AMBER):
    d = ImageDraw.Draw(img)
    f = ImageFont.truetype(FONT_B, 30)
    y = 44
    d.text((70, y), text, font=f, fill=color)


def small_note(img, text):
    d = ImageDraw.Draw(img)
    f = ImageFont.truetype(FONT_R, 24)
    tw = d.textlength(text, font=f)
    d.text((W - 70 - tw, H - 58), text, font=f, fill=(190, 195, 205))


def draw_text(img, xy, text, size, fill, stroke=7):
    d = ImageDraw.Draw(img)
    f = ImageFont.truetype(FONT_B, size)
    xy = (int(xy[0]), int(xy[1]))
    d.text(xy, str(text), font=f, fill=fill, stroke_width=int(stroke), stroke_fill=(3, 5, 10))
    return d.textlength(text, font=f)


def card(plate, out, headline=None, sub=None, tag=None, dim=0.0, headline_size=118,
         sub_color=CYAN, note=None, headline_xy=(70, 780), sub_xy=None):
    img = cover(plate)
    if dim > 0:
        img = Image.blend(img, Image.new("RGB", (W, H), (3, 5, 10)), dim)
    img = bottom_gradient(img)
    if tag:
        top_chip(img, tag)
    x, y = headline_xy
    if headline:
        # shrink to fit if too wide
        size = headline_size
        f = ImageFont.truetype(FONT_B, size)
        while ImageDraw.Draw(img).textlength(headline, font=f) > W - 140 and size > 60:
            size -= 4
            f = ImageFont.truetype(FONT_B, size)
        draw_text(img, (x, y), headline, size, WHITE, max(5, size // 18))
        if sub:
            if sub_xy is not None:
                sx, sy = sub_xy[0], sub_xy[1]
            else:
                sx, sy = x, y + size + 22
            draw_text(img, (sx, sy), sub, 52, sub_color, 4)
    if note:
        small_note(img, note)
    img.save(out)
    return out


def caption_overlay(out, caption, note="OFFLINE STAGED SHOWCASE · REAL GAMEPLAY"):
    """RGBA overlay with caption + gradient bottom band."""
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    # gradient band
    grad = Image.new("L", (1, H), 0)
    px = grad.load()
    y0 = int(H * 0.62)
    for y in range(H):
        if y < y0:
            px[0, y] = 0
        else:
            t = (y - y0) / (H - y0)
            px[0, y] = int(200 * (t ** 1.4))
    band = Image.new("RGBA", (W, H), (3, 5, 10, 0))
    band.putalpha(grad.resize((W, H)))
    img = Image.alpha_composite(img, band)
    d = ImageDraw.Draw(img)
    # caption bottom-left
    size = 78
    f = ImageFont.truetype(FONT_B, size)
    while d.textlength(caption, font=f) > W - 160 and size > 44:
        size -= 4
        f = ImageFont.truetype(FONT_B, size)
    d.text((70, H - 180), caption, font=f, fill=(255, 255, 255, 255),
           stroke_width=5, stroke_fill=(3, 5, 10, 255))
    fn = ImageFont.truetype(FONT_R, 24)
    tw = d.textlength(note, font=fn)
    d.text((W - 70 - tw, H - 56), note, font=fn, fill=(215, 220, 230, 230))
    img.save(out)
    return out


def render_still(png, dur, out, zoom=0.055, direction=1):
    frames = max(1, int(round(dur * FPS)))
    if direction >= 0:
        z = "1+%g*on/%d" % (zoom, frames - 1)
    else:
        z = "%g-%g*on/%d" % (1 + zoom, zoom, frames - 1)
    vf = ("zoompan=z='%s':d=1:x='iw/2-(iw/zoom/2)':y='ih/2-(ih/zoom/2)':s=%dx%d:fps=%d,format=yuv420p"
          % (z, W, H, FPS))
    run(["ffmpeg", "-y", "-loglevel", "error", "-loop", "1", "-framerate", str(FPS),
         "-i", png, "-t", "%.3f" % dur, "-vf", vf,
         "-c:v", "libx264", "-preset", "medium", "-crf", "17", "-pix_fmt", "yuv420p", out])
    return out


def render_clip(capture, ss, dur, out, overlay=None, scale=True):
    cmd = ["ffmpeg", "-y", "-loglevel", "error", "-ss", "%.3f" % ss, "-t", "%.3f" % dur, "-i", capture]
    if overlay:
        cmd += ["-i", overlay]
        if scale:
            fc = "[0:v]scale=%d:%d:flags=lanczos,format=yuv420p[v];[v][1:v]overlay=0:0,format=yuv420p" % (W, H)
        else:
            fc = "[0:v]format=yuv420p[v];[v][1:v]overlay=0:0,format=yuv420p"
        cmd += ["-filter_complex", fc]
    else:
        cmd += ["-vf", "scale=%d:%d:flags=lanczos,format=yuv420p" % (W, H)]
    cmd += ["-an", "-frames:v", str(int(round(dur * FPS))),
            "-c:v", "libx264", "-preset", "medium", "-crf", "17", "-pix_fmt", "yuv420p", out]
    run(cmd)
    return out


def decode_audio(src, sr=48000):
    """Decode any audio-capable file to float32 stereo numpy (n,2)."""
    r = subprocess.run(["ffmpeg", "-v", "error", "-i", src, "-vn", "-f", "f32le",
                        "-ac", "2", "-ar", str(sr), "-"], capture_output=True)
    if r.returncode != 0:
        raise SystemExit("audio decode failed: " + r.stderr.decode()[:500])
    a = np.frombuffer(r.stdout, dtype="<f4")
    return a.reshape(-1, 2).copy()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--plates", default=os.path.expanduser("~/kiepie-highlights-build/cinematic"))
    ap.add_argument("--capture", required=True)
    ap.add_argument("--out-dir", default=os.path.expanduser("~/kiepie-highlights-build/final"))
    ap.add_argument("--work", default="/tmp/kq_trailer_work")
    ap.add_argument("--repo", default=os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    ap.add_argument("--fps", type=int, default=30)
    args = ap.parse_args()

    os.makedirs(args.out_dir, exist_ok=True)
    os.makedirs(args.work, exist_ok=True)
    cards_dir = os.path.join(args.work, "cards")
    scenes_dir = os.path.join(args.work, "scenes")
    os.makedirs(cards_dir, exist_ok=True)
    os.makedirs(scenes_dir, exist_ok=True)
    P = args.plates
    sfx_dir = os.path.join(args.repo, "godot", "assets", "sfx")

    note = "STAGED OFFLINE SHOWCASE · REAL GAMEPLAY"

    # ---------------- card builders ----------------
    def c_path(name):
        return os.path.join(cards_dir, name + ".png")

    card(os.path.join(P, "lineup.png"), c_path("title"), "KIEPIE QUAD", "B A T T L E   T R A I L E R",
         tag="KIEPIE QUAD // BATTLE TRAILER", dim=0.55, headline_size=168,
         headline_xy=(110, 640), sub_xy=(116, 850))
    card(os.path.join(P, "lineup.png"), c_path("lineup"), "5 RIDERS. ONE ARENA.",
         sub="Pick your ride. Own the chaos.", tag="THE ROSTER", dim=0.12, headline_size=112,
         note=note)
    heroes = [
        ("kiepie_quad", "KIEPIE QUAD", "MACHINE GUN"),
        ("nardus", "NARDUS", "BANANA CANNON"),
        ("bigben", "BIG-BEN", "F1 AUTOCANNON"),
        ("evan", "EVAN THE SKELETON", "RIFF BLASTER"),
        ("lea", "LEA UNICORN", "HORN RAPID FIRE"),
    ]
    for key, name, weapon in heroes:
        card(os.path.join(P, key + ".png"), c_path("hero_" + key), name, weapon,
             tag="RIDER FILE // " + key.upper(), headline_size=124)
    card(os.path.join(P, "lineup.png"), c_path("choose"), "CHOOSE YOUR RIDE",
         sub="Five riders. Five signature weapons.", tag="THE LINEUP", dim=0.35, headline_size=132)
    card(os.path.join(P, "lineup.png"), c_path("cta"), "PLAY KIEPIE QUAD",
         sub="kiepie-quad-web.vercel.app", tag="YOUR TURN", dim=0.45, headline_size=150,
         sub_color=AMBER, note="Offline staged showcase · real game assets & weapons")

    # ---------------- scene plan ----------------
    # (kind, arg, duration, caption/extra)
    scenes = []

    def add_still(name, dur, zoom=0.055, direction=1):
        out = os.path.join(scenes_dir, "s%02d.mp4" % len(scenes))
        render_still(c_path(name), dur, out, zoom, direction)
        scenes.append((out, dur, "still", name))

    def add_clip(ss, dur, caption):
        ov = caption_overlay(os.path.join(cards_dir, "cap_%02d.png" % len(scenes)), caption, note)
        out = os.path.join(scenes_dir, "s%02d.mp4" % len(scenes))
        render_clip(args.capture, ss, dur, out, overlay=ov)
        scenes.append((out, dur, "clip", caption))

    add_still("title", 3.0, 0.06)
    add_still("lineup", 3.0, 0.04)
    for key, _, _ in heroes:
        add_still("hero_" + key, 1.0, 0.07)
    add_clip(3.10, 4.5, "FIVE RIDERS. REAL WEAPONS.")
    add_clip(4.90, 3.5, "LIGHTNING. ROCKETS. CHAOS.")
    add_clip(8.60, 4.0, "NO MERCY.")
    add_still("choose", 3.0, 0.04)
    add_clip(3.20, 4.0, "OWN THE ARENA.")
    add_clip(8.50, 4.0, "KIEPIE QUAD")
    for key, _, _ in heroes:
        add_still("hero_" + key, 1.0, 0.05, direction=-1)
    add_still("cta", 6.0, 0.03)

    total = sum(s[1] for s in scenes)
    print("TOTAL %.2f s in %d scenes" % (total, len(scenes)))

    # concat
    lst = os.path.join(args.work, "concat.txt")
    with open(lst, "w") as fh:
        for out, _, _, _ in scenes:
            fh.write("file '%s'\n" % out)
    silent = os.path.join(args.work, "video_silent.mp4")
    run(["ffmpeg", "-y", "-loglevel", "error", "-f", "concat", "-safe", "0", "-i", lst,
         "-c", "copy", silent])

    # ---------------- audio ----------------
    sr = 48000
    n_total = int(round(total * sr))
    mix = np.zeros((n_total, 2), dtype=np.float64)

    # music bed: loop the project's electric guitar score
    guitar = decode_audio(os.path.join(args.repo, "assets", "splash_electric_guitar.wav"), sr)
    reps = int(math.ceil(n_total / len(guitar)))
    bed = np.tile(guitar, (reps, 1))[:n_total].astype(np.float64)
    bed *= 10 ** (-15.0 / 20.0)   # 15 dB down: bed level under narration-free mix

    # music envelope: intro fade, outro fade, duck during gameplay clips
    env = np.ones(n_total)
    fade_in = int(0.5 * sr)
    env[:fade_in] = np.linspace(0, 1, fade_in)
    fade_out = int(2.2 * sr)
    env[-fade_out:] = np.linspace(1, 0, fade_out)
    t_cursor = 0.0
    for out, dur, kind, _ in scenes:
        if kind == "clip":
            a = int(t_cursor * sr)
            b = int((t_cursor + dur) * sr)
            ramp = int(0.18 * sr)
            env[a:a + ramp] *= np.linspace(1.0, 0.42, ramp)
            env[a + ramp:b - ramp] *= 0.42
            env[b - ramp:b] *= np.linspace(0.42, 1.0, ramp)
        t_cursor += dur
    mix += bed * env[:, None]

    # gameplay audio from the capture (real in-game SFX incl. the new pack)
    cap_audio = decode_audio(args.capture, sr)
    t_cursor = 0.0
    for out, dur, kind, _ in scenes:
        if kind == "clip":
            # find corresponding capture offset by scene order: recompute from definition
            pass
        t_cursor += dur
    # we re-walk with explicit offsets used above
    clip_offsets = [3.10, 4.90, 8.60, 3.20, 8.50]
    clip_idx = 0
    t_cursor = 0.0
    for out, dur, kind, _ in scenes:
        if kind == "clip":
            ss = clip_offsets[clip_idx]; clip_idx += 1
            a0 = int(ss * sr); a1 = min(len(cap_audio), int((ss + dur) * sr))
            seg = cap_audio[a0:a1].astype(np.float64) * 0.92
            fade = int(0.04 * sr)
            if len(seg) > 2 * fade:
                seg[:fade] *= np.linspace(0, 1, fade)[:, None]
                seg[-fade:] *= np.linspace(1, 0, fade)[:, None]
            b0 = int(t_cursor * sr)
            b1 = min(n_total, b0 + len(seg))
            mix[b0:b1] += seg[: b1 - b0]
        t_cursor += dur

    # SFX accents at key cuts (from the new pack)
    def sfx(name):
        return decode_audio(os.path.join(sfx_dir, name + ".wav"), sr).astype(np.float64)

    def put(name, at, gain):
        s = sfx(name)
        b0 = int(at * sr)
        b1 = min(n_total, b0 + len(s))
        mix[b0:b1] += s[: b1 - b0] * gain

    put("explosion", 0.05, 0.50)       # title slam
    put("pickup", 3.05, 0.30)
    put("cannon_fire", 11.05, 0.45)     # first battle cut
    put("turbo", 15.45, 0.45)
    put("explosion", 19.10, 0.55)       # payoff start
    put("kill", 26.05, 0.35)
    put("explosion", 30.05, 0.55)
    put("respawn", 39.05, 0.35)

    # normalise / limit
    peak = float(np.max(np.abs(mix))) or 1.0
    mix *= 0.89 / peak
    pcm = np.clip(mix, -1.0, 1.0)
    pcm16 = (pcm * 32767.0).astype("<i2")
    mix_wav = os.path.join(args.work, "mix.wav")
    with wave.open(mix_wav, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes(pcm16.tobytes())

    final = os.path.join(args.out_dir, "Kiepie-Quad-Battle-Trailer-1080p.mp4")
    run(["ffmpeg", "-y", "-loglevel", "error", "-i", silent, "-i", mix_wav,
         "-map", "0:v", "-map", "1:a", "-c:v", "copy", "-c:a", "aac", "-b:a", "192k",
         "-af", "loudnorm=I=-14:TP=-2.5:LRA=11", "-ar", str(sr), "-shortest",
         "-movflags", "+faststart", final])
    print("FINAL", final)


if __name__ == "__main__":
    main()
