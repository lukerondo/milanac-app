"""Intro per Google Play e App Store: gli striscioni con i nomi dei ragazzi davanti ai fumogeni.

L'intro di sempre (assets/video/intro.mp4) fa vedere maglie, stemmi, sponsor e uno stadio di
altri: i negozi possono rifiutare l'app. Qui si tiene solo la stoffa degli striscioni, ritagliata
dai fotogrammi, su una curva di fumo rosso; dell'audio solo i tratti senza voci. I due workflow
dei negozi mettono questo file al posto dell'altro prima di compilare.

Uso: python3 tools/video/negozi/monta.py USCITA.mp4   (servono ffmpeg, numpy e opencv)
"""
import os
import subprocess
import sys

import cv2
import numpy as np

ROOT = os.path.join(os.path.dirname(__file__), '../../..')
SRC = os.path.join(ROOT, 'assets/video/intro.mp4')
W, H, FPS = 720, 1280, 24
# Primo e ultimo fotogramma di ogni striscione nell'originale.
BANNERS = [(1, 19), (41, 59), (81, 99), (121, 139), (161, 179), (201, 219)]
SMOKE = (436, 446)  # la curva di fumo, prima che si scurisca
END = 40  # i fotogrammi finali, solo fumo


def frames():
    raw = subprocess.run(['ffmpeg', '-v', 'error', '-i', SRC, '-f', 'rawvideo', '-pix_fmt', 'bgr24', '-'],
                         check=True, capture_output=True).stdout
    return np.frombuffer(raw, np.uint8).reshape(-1, H, W, 3)


def cloth(im):
    """La stoffa con il suo orlo rosso, sfumata di due pixel; via bandiere, tetto e cartelloni."""
    hsv = cv2.cvtColor(im, cv2.COLOR_BGR2HSV)
    cream = cv2.inRange(hsv, (12, 18, 95), (38, 120, 255))
    cream = cv2.morphologyEx(cream, cv2.MORPH_OPEN, np.ones((5, 5), np.uint8))
    n, lab, stats, _ = cv2.connectedComponentsWithStats(cream)
    big = lab == 1 + np.argmax(stats[1:, cv2.CC_STAT_AREA])
    mask = np.zeros((H, W), np.uint8)
    # Bordo superiore e inferiore colonna per colonna: le lettere restano dentro.
    ys = np.where(big.any(0), big.argmax(0), -1)
    ye = np.where(big.any(0), H - 1 - big[::-1].argmax(0), -1)
    xs = np.flatnonzero(ys >= 0)
    top = cv2.medianBlur(ys[xs].astype(np.float32).reshape(1, -1), 5).ravel()
    bot = cv2.medianBlur(ye[xs].astype(np.float32).reshape(1, -1), 5).ravel()
    hem = 8
    for x, a, b in zip(xs, top, bot):
        mask[max(0, int(a) - hem):int(b) + hem + 1, x] = 255
    mask = cv2.dilate(mask, np.ones((1, 2 * hem + 1), np.uint8)) if xs[0] > 2 or xs[-1] < W - 3 else mask
    return cv2.GaussianBlur(mask, (0, 0), 1.2).astype(np.float32)[..., None] / 255


def main(out):
    f = frames()
    smoke = [f[i].astype(np.float32) for i in range(SMOKE[0], SMOKE[1] + 1)]

    def back(t):
        """Il fumo rallentato otto volte, avanti e indietro, con una zoomata lenta."""
        p = (t / 8) % (2 * (len(smoke) - 1))
        p = min(p, 2 * (len(smoke) - 1) - p)
        i = int(p)
        im = cv2.addWeighted(smoke[i], 1 - (p - i), smoke[min(i + 1, len(smoke) - 1)], p - i, 0)
        z = 1.12 + t * .0012
        m = cv2.getRotationMatrix2D((W / 2, H * .62), 0, z)
        return cv2.warpAffine(im, m, (W, H), flags=cv2.INTER_LINEAR)

    enc = subprocess.Popen(
        ['ffmpeg', '-v', 'error', '-y', '-f', 'rawvideo', '-pix_fmt', 'bgr24', '-s', f'{W}x{H}', '-r', str(FPS),
         '-i', '-', '-i', SRC, '-filter_complex',
         # Il boato di quando entrano in campo e il brusio, poi i fumogeni che si spengono.
         '[1:a]atrim=9.15:14.05,asetpts=PTS-STARTPTS[a];[1:a]atrim=17.75:19.77,asetpts=PTS-STARTPTS[b];'
         '[a][b]acrossfade=d=0.35:c1=tri:c2=tri,afade=t=in:d=0.25,loudnorm=I=-16:TP=-2:LRA=7,'
         'aresample=44100,apad[o]', '-map', '0:v', '-map', '[o]', '-shortest',
         '-c:v', 'libx264', '-crf', '23', '-preset', 'slow', '-pix_fmt', 'yuv420p', '-movflags', '+faststart',
         '-c:a', 'aac', '-b:a', '128k', out], stdin=subprocess.PIPE)
    t = 0
    for a, b in BANNERS:
        for k, i in enumerate(range(a, b + 1)):
            im, m = f[i].astype(np.float32), cloth(f[i])
            z = 1 + .0016 * k
            mat = cv2.getRotationMatrix2D((W / 2, H / 2), 0, z)
            im, m = cv2.warpAffine(im, mat, (W, H)), cv2.warpAffine(m, mat, (W, H))[..., None]
            # Il rosso dei fumogeni si riflette appena sulla stoffa.
            bg = back(t)
            fg = im * .93 + np.array([14., 12., 40.]) * .55
            fr = bg * (1 - m) + fg * m
            if k < 2:
                fr = fr * (1 - (.5, .22)[k]) + 255 * (.5, .22)[k]
            enc.stdin.write(np.clip(fr, 0, 255).astype(np.uint8).tobytes())
            t += 1
    for k in range(END):
        fr = back(t) * min(1, (END - 1 - k) / 20)
        enc.stdin.write(np.clip(fr, 0, 255).astype(np.uint8).tobytes())
        t += 1
    enc.stdin.close()
    if enc.wait():
        sys.exit('ffmpeg non è riuscito')
    print('fotogrammi', t, 'durata', round(t / FPS, 2), 's')


if __name__ == '__main__':
    main(sys.argv[1])
