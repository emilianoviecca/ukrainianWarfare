# Genera texture ripetibili, icona e suoni del gioco. Uso: python3 tools/make_assets.py assets
import numpy as np, sys
from PIL import Image, ImageDraw, ImageFilter
out = sys.argv[1]
rng = np.random.default_rng(2026)
N = 512

def fnoise(n=N, beta=1.8, seed=0, lo=2.0, hi=None):
    """Rumore ripetibile (periodico) con spettro 1/f^beta, normalizzato in 0..1."""
    r = np.random.default_rng(seed)
    w = r.normal(size=(n, n))
    f = np.fft.fft2(w)
    ky = np.fft.fftfreq(n)[:, None] * n; kx = np.fft.fftfreq(n)[None, :] * n
    k = np.sqrt(kx ** 2 + ky ** 2); k[0, 0] = 1
    amp = k ** (-beta / 2)
    if lo: amp[k < lo] *= (k[k < lo] / lo) ** 2
    if hi: amp[k > hi] = 0
    a = np.real(np.fft.ifft2(f * amp))
    a -= a.min(); a /= a.max()
    return a

def save_rgb(a, name, size=None):
    im = Image.fromarray((np.clip(a, 0, 1) * 255).astype('uint8'))
    if size: im = im.resize((size, size), Image.LANCZOS)
    im.save(f'{out}/{name}.dat', format='PNG')

def save_rgba(a, name):
    Image.fromarray((np.clip(a, 0, 1) * 255).astype('uint8'), 'RGBA').save(f'{out}/{name}.dat', format='PNG')

def col(*c): return np.array(c, float) / 255

# --- erba: macchie di colore + fili sottili ---
n1 = fnoise(beta=2.2, seed=1); n2 = fnoise(beta=1.4, seed=2); n3 = fnoise(beta=0.6, seed=3, lo=60)
g = col(84, 104, 44) * (1 - n1[..., None]) + col(118, 128, 58) * n1[..., None]
dry = np.clip((n2 - 0.58) * 5, 0, 1)[..., None]
g = g * (1 - dry * 0.7) + col(140, 128, 74) * dry * 0.7
g *= (0.72 + 0.5 * n3)[..., None]
save_rgb(g, 'grass')

# --- terra battuta dei sentieri ---
n1 = fnoise(beta=2.0, seed=4); n2 = fnoise(beta=0.7, seed=5, lo=40)
d = col(112, 92, 66) * (1 - n1[..., None]) + col(146, 124, 92) * n1[..., None]
pebble = (fnoise(beta=0.2, seed=6, lo=90) > 0.82)[..., None]
d = d * (0.78 + 0.4 * n2)[..., None]
d = np.where(pebble, d * 1.18 + 0.03, d)
save_rgb(d, 'dirt')

# --- fango delle sponde ---
n1 = fnoise(beta=2.1, seed=7); n2 = fnoise(beta=0.8, seed=8, lo=30)
m = col(66, 56, 42) * (1 - n1[..., None]) + col(92, 80, 58) * n1[..., None]
m *= (0.8 + 0.35 * n2)[..., None]
save_rgb(m, 'mud')

# --- intonaco chiaro (tinto per vertice) ---
n1 = fnoise(beta=2.3, seed=9); n2 = fnoise(beta=0.5, seed=10, lo=80)
p = (0.80 + 0.12 * n1 + 0.10 * n2)[..., None] * np.array([1, 0.985, 0.95])
stain = np.clip((fnoise(beta=2.6, seed=11) - 0.68) * 4, 0, 1)[..., None]
p = p * (1 - stain * 0.25)
save_rgb(p, 'plaster')

# --- mattoni ---
yy, xx = np.mgrid[0:N, 0:N]
bh, bw = 32, 64
row = yy // bh; off = (row % 2) * (bw // 2)
mort = ((yy % bh) < 4) | (((xx + off) % bw) < 4)
bid = (row * 97 + (xx + off) // bw * 13) % 23
base = col(150, 74, 52) + (bid[..., None] / 23 - 0.5) * col(40, 22, 14)
nb = fnoise(beta=0.6, seed=12, lo=60)
b = base * (0.82 + 0.3 * nb)[..., None]
b = np.where(mort[..., None], col(170, 162, 150) * (0.8 + 0.2 * nb)[..., None], b)
save_rgb(b, 'brick')

# --- coppi del tetto: file di tegole con ombra in basso ---
th, tw = 42, 40
row = yy // th; off = (row % 2) * (tw // 2)
u = ((xx + off) % tw) / tw; v = (yy % th) / th
curve = np.sin(u * np.pi) ** 0.6
shade = 0.55 + 0.45 * curve * (0.6 + 0.4 * v)
shade = np.where(v > 0.86, 0.35, shade)
tid = ((row * 31 + (xx + off) // tw * 7) % 11)[..., None] / 11
t = (col(150, 62, 38) * (1 - tid) + col(176, 92, 58) * tid) * shade[..., None]
t *= (0.85 + 0.25 * fnoise(beta=1.2, seed=13))[..., None]
save_rgb(t, 'roof')

# --- assi di legno (porte, pavimenti, ponti) ---
pw = 64
plank = xx // pw
grain = fnoise(beta=1.0, seed=14, lo=4)
grain = np.roll(grain, 0, 0)
stretch = np.array(Image.fromarray((grain * 255).astype('uint8')).resize((N // 8, N), Image.BICUBIC).resize((N, N), Image.BICUBIC), float) / 255
pid = (plank * 37 % 9)[..., None] / 9
w = (col(108, 74, 44) * (1 - pid) + col(138, 98, 60) * pid) * (0.75 + 0.45 * stretch)[..., None]
w = np.where(((xx % pw) < 3)[..., None], w * 0.45, w)
save_rgb(w, 'wood')

# --- corteccia ---
bk = np.array(Image.fromarray((fnoise(beta=1.3, seed=15) * 255).astype('uint8')).resize((N // 6, N), Image.BICUBIC).resize((N, N), Image.BICUBIC), float) / 255
bark = col(70, 58, 46) * (0.55 + 0.75 * bk)[..., None]
save_rgb(bark, 'bark', 256)

# --- corteccia di betulla ---
bb = fnoise(beta=1.6, seed=16)
birch = col(222, 220, 210) * (0.85 + 0.15 * bb)[..., None]
marks = (np.array(Image.fromarray((fnoise(beta=1.1, seed=17) * 255).astype('uint8')).resize((N, N // 10), Image.BICUBIC).resize((N, N), Image.NEAREST), float) / 255) > 0.72
birch = np.where(marks[..., None], col(40, 38, 34), birch)
save_rgb(birch, 'birch', 256)

# --- roccia ---
r1 = fnoise(beta=2.0, seed=18); r2 = fnoise(beta=0.9, seed=19, lo=20)
crack = np.abs(fnoise(beta=1.8, seed=20) - 0.5) < 0.012
rk = col(118, 116, 110) * (0.6 + 0.35 * r1 + 0.25 * r2)[..., None]
moss = np.clip((fnoise(beta=2.4, seed=21) - 0.6) * 4, 0, 1)[..., None]
rk = rk * (1 - moss * 0.6) + col(78, 96, 48) * moss * 0.6
rk = np.where(crack[..., None], rk * 0.5, rk)
save_rgb(rk, 'rock')

# --- fogliame di conifera (usato senza trasparenza, su coni) ---
f1 = fnoise(beta=0.9, seed=22, lo=30); f2 = fnoise(beta=2.0, seed=23)
fol = col(34, 58, 34) * (0.55 + 0.6 * f1 + 0.2 * f2)[..., None]
save_rgb(fol, 'needles', 256)

# --- ciuffo di foglie con trasparenza (latifoglie) ---
S = 512
leaf = np.zeros((S, S, 4))
im = Image.new('RGBA', (S, S), (0, 0, 0, 0)); dr = ImageDraw.Draw(im)
r = np.random.default_rng(24)
for i in range(1700):
    a = r.uniform(0, 2 * np.pi); rad = S * 0.47 * np.sqrt(r.uniform(0, 1))
    x = S / 2 + np.cos(a) * rad; y = S / 2 + np.sin(a) * rad * 0.92
    ln = r.uniform(10, 22); ang = r.uniform(0, np.pi)
    dx, dy = np.cos(ang) * ln, np.sin(ang) * ln
    k = r.uniform(0.6, 1.15) * (0.75 + 0.35 * (1 - rad / (S * 0.47)))
    c = (int(58 * k), int(92 * k), int(38 * k), 255)
    dr.polygon([(x - dx, y - dy), (x - dy * 0.35, y + dx * 0.35), (x + dx, y + dy), (x + dy * 0.35, y - dx * 0.35)], fill=c)
im.save(f'{out}/leaves.dat', format='PNG')

# --- ciuffo d'erba con trasparenza ---
im = Image.new('RGBA', (256, 256), (0, 0, 0, 0)); dr = ImageDraw.Draw(im)
for i in range(70):
    x = r.uniform(20, 236); h = r.uniform(90, 240); bend = r.uniform(-40, 40); w = r.uniform(4, 9)
    k = r.uniform(0.75, 1.2)
    c = (int(92 * k), int(118 * k), int(48 * k), 255)
    dr.polygon([(x - w, 256), (x + w, 256), (x + bend, 256 - h)], fill=c)
im.save(f'{out}/grass_tuft.dat', format='PNG')

# --- dettaglio per l'acqua e il terreno ---
save_rgb(np.repeat(fnoise(n=256, beta=1.5, seed=25)[..., None], 3, -1), 'detail')

# --- fumo ---
yy2, xx2 = np.mgrid[-1:1:64j, -1:1:64j]
a = np.clip(1 - np.sqrt(xx2 ** 2 + yy2 ** 2), 0, 1) ** 1.3 * (0.55 + 0.9 * fnoise(n=64, beta=1.5, seed=26))
s = np.zeros((64, 64, 4)); s[..., :3] = 1; s[..., 3] = np.clip(a, 0, 1)
save_rgba(s, 'smoke')

# --- icona dell'app: elmetto e mirino ---
ic = Image.new('RGB', (432, 432), (46, 54, 40)); d = ImageDraw.Draw(ic)
d.rectangle([0, 300, 432, 432], fill=(84, 88, 92))
d.pieslice([96, 110, 336, 350], 180, 360, fill=(214, 206, 180))
d.rectangle([80, 226, 352, 250], fill=(214, 206, 180))
d.ellipse([168, 248, 264, 344], outline=(240, 64, 48), width=12)
d.line([216, 232, 216, 360], fill=(240, 64, 48), width=8); d.line([152, 296, 280, 296], fill=(240, 64, 48), width=8)
ic.save(f'{out}/../icon.png')
Image.new('RGB', (432, 432), (46, 54, 40)).save(f'{out}/../icon_bg.png')


# --- mimetiche (ripetibili): NATO grigia urbana, Russia verde boschiva ---
def camo(pal, seed):
    a = np.zeros((N, N, 3)); a[...] = col(*pal[0])
    for k, c in enumerate(pal[1:]):
        n = fnoise(beta=2.6, seed=seed + k, lo=3)
        m = (n > 0.58 - k * 0.02)[..., None]
        a = np.where(m, col(*c), a)
    a *= (0.9 + 0.15 * fnoise(beta=0.5, seed=seed + 9, lo=80))[..., None]
    return a
save_rgb(camo([(128, 126, 120), (92, 91, 88), (160, 158, 150), (66, 65, 62)], 60), 'camo_nato', 256)
save_rgb(camo([(86, 100, 58), (54, 72, 40), (112, 110, 72), (40, 46, 32)], 70), 'camo_ru', 256)

# --- Icone originali dei comandi (bianche/ottone su fondo trasparente) ---
S=1024; W=(244,244,236,255); G=(190,190,182,255)
def ring(d,r=470,w=16,col=W,gaps=((40,50),(130,140),(220,230),(310,320))):
    c=S/2; last=0
    for a,b in gaps:
        d.arc([c-r,c-r,c+r,c+r],last,a,fill=col,width=w); last=b
    d.arc([c-r,c-r,c+r,c+r],last,360,fill=col,width=w)
def bullet(l=620,w=150,angle=45,cx=512,cy=512,flat=False):
    B=Image.new('RGBA',(S,S),(0,0,0,0)); d=ImageDraw.Draw(B)
    x0=cx-w/2; y0=cy-l/2; case=y0+l*.40
    if flat: col=[W,W,W]
    else: col=[(232,198,120,255),(198,120,72,255),(160,150,130,255)]
    d.rectangle([x0,case,x0+w,y0+l],fill=col[0])
    pts=[(cx,y0)]+[(x0+w*t,case-(1-(abs(t-.5)*2)**2)**.5*l*.34-l*.01 if False else case-(1-(abs(t-.5)*2)**2.2)*l*.40) for t in (.5,)]
    tip=[(cx+np.sin(t)*w/2, case-np.cos(t)*l*.40) for t in np.linspace(-np.pi/2,np.pi/2,36)]
    d.polygon(tip,fill=col[1])
    d.rectangle([x0,case-l*.02,x0+w,case+l*.035],fill=(120,88,50,255) if not flat else (40,40,40,0))
    d.rectangle([x0-w*.05,y0+l*.94,x0+w*1.05,y0+l],fill=col[2])
    if not flat:
        d.rectangle([x0+w*.12,case+l*.05,x0+w*.3,y0+l*.92],fill=(250,226,170,255))
    return B.rotate(angle,resample=Image.BICUBIC,center=(cx,cy))
def save_icon(im,n): im.resize((256,256),Image.LANCZOS).save(f'{out}/icon_{n}.dat',format='PNG')
# Spara: proiettile in diagonale dentro un anello
im=Image.new('RGBA',(S,S),(0,0,0,0)); d=ImageDraw.Draw(im); ring(d); im.alpha_composite(bullet(620,150,-45)); save_icon(im,'fire')
# Ricarica: tre proiettili con freccia circolare
im=Image.new('RGBA',(S,S),(0,0,0,0)); d=ImageDraw.Draw(im); c=S/2; r=430
d.arc([c-r,c-r,c+r,c+r],-55,205,fill=W,width=44)
d.arc([c-r,c-r,c+r,c+r],235,275,fill=W,width=44)
a=np.radians(-55); p=(c+np.cos(a)*r,c+np.sin(a)*r); dirv=np.array([np.sin(a),-np.cos(a)])*-1; n=np.array([np.cos(a),np.sin(a)])
d.polygon([tuple(np.array(p)+n*92),tuple(np.array(p)-n*92),tuple(np.array(p)-dirv*-1*0+dirv*-125)],fill=W)
for x,y in ((372,548),(512,500),(652,548)): im.alpha_composite(bullet(380,92,0,x,y,flat=True))
save_icon(im,'reload')
# Mira: mirino ad anello con tacche; la scritta la disegna il gioco
im=Image.new('RGBA',(S,S),(0,0,0,0)); d=ImageDraw.Draw(im); ring(d,r=440,w=30,gaps=((35,55),(125,145),(215,235),(305,325)))
for a,b in (((512,8),(512,130)),((512,894),(512,1016)),((8,512),(130,512)),((894,512),(1016,512))): d.line([a,b],fill=W,width=34)
save_icon(im,'aim')

# --- audio (16 bit mono 22050 Hz) ---
SR = 22050
def save(name, x):
    x = np.clip(x, -1, 1); (x * 32000).astype('<i2').tofile(f'{out}/{name}.bin')
def lp(x, a):
    y = np.zeros_like(x); s = 0.
    for i, v in enumerate(x): s += a * (v - s); y[i] = s
    return y
def shot(dur, decay, tone, lpa, g=1., tail=0.0):
    t = np.arange(int(SR * dur)) / SR; e = np.exp(-t * decay); w = lp(rng.normal(0, 1, len(t)), lpa)
    b = np.sin(2 * np.pi * tone * t * np.exp(-t * 12)) * np.exp(-t * decay * .8)
    x = (w / np.abs(w).max() * .75 + b * .55) * e * g
    if tail:
        echo = np.zeros_like(x); k = int(SR * 0.09); echo[k:] = x[:-k] * tail; x = x + lp(echo, 0.2)
    return x
save('sniper', shot(.9, 8, 70, .28, 1., 0.5))
save('terminator', shot(.36, 17, 105, .36, 1.))
save('wasp', shot(.22, 26, 170, .5, .75))
save('deagle', shot(.4, 16, 120, .38, .95, 0.3))
save('enemy', shot(.4, 14, 90, .14, 1.))
def click(fr, dur, g=.5):
    t = np.arange(int(SR * dur)) / SR; return np.sin(2 * np.pi * fr * t) * np.exp(-t * 90) * g + rng.normal(0, .2, len(t)) * np.exp(-t * 160)
save('reload', np.concatenate([click(1500, .1), np.zeros(5500), click(1000, .12), np.zeros(3000), click(1800, .1)]))
save('hit', click(2600, .07, .5))
save('dry', click(3200, .05, .35))
save('step', lp(rng.normal(0, .7, 1800), .2) * np.exp(-np.arange(1800) / 300))
t = np.arange(int(SR * .26)) / SR
save('hurt', np.sin(2 * np.pi * (110 - 120 * t) * t) * np.exp(-t * 12) * .9 + lp(rng.normal(0, .3, len(t)), .3) * np.exp(-t * 20))
save('pick', np.sin(2 * np.pi * (700 + 900 * (t > .09)) * t) * np.exp(-t * 11) * .45)
t = np.arange(int(SR * .25)) / SR
sw = lp(rng.normal(0, 1, len(t)), .35) * np.sin(np.pi * t / .25) ** 2
save('swish', sw / np.abs(sw).max() * .55)
t = np.arange(int(SR * .14)) / SR
save('thud', (lp(rng.normal(0, 1, len(t)), .08) * 4 + np.sin(2 * np.pi * 80 * t)) * np.exp(-t * 30) * .5)
t = np.arange(int(SR * .7)) / SR
cr = np.sin(2 * np.pi * (180 + 60 * np.sin(t * 23)) * t) * (0.5 + 0.5 * np.sign(np.sin(2 * np.pi * 31 * t))) * np.exp(-t * 3) * .25
save('door', cr + lp(rng.normal(0, .3, len(t)), .1) * np.exp(-t * 6))
t = np.arange(int(SR * .5)) / SR
save('splash', lp(rng.normal(0, 1, len(t)), .3) * np.exp(-t * 7) * .5)
L = SR * 4; v = lp(rng.normal(0, 1, L), .018); v = v / np.abs(v).max() * .6; f = SR // 2
v[:f] = v[:f] * np.linspace(0, 1, f) + v[-f:] * np.linspace(1, 0, f); save('wind', v[:L - f])
# uccelli lontani in loop
L = SR * 6; x = np.zeros(L)
for i in range(9):
    s0 = rng.integers(0, L - SR); fr = rng.uniform(2500, 4200)
    for j in range(rng.integers(2, 5)):
        t = np.arange(int(SR * .09)) / SR; k = s0 + j * int(SR * .13)
        x[k:k + len(t)] += np.sin(2 * np.pi * (fr + 900 * np.sin(t * 60)) * t) * np.sin(np.pi * t / .09) * .12
save('birds', x)
print('ok')
