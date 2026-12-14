#!/usr/bin/env bash
# Compare what camptocamp.org stores and serves with other encodings, on your own photos, side by side at 100 %.
#
#   brew install node            # once (sharp brings its own libvips: the same encoders as c2c_images)
#   brew install jpeg-xl         # optional: adds SSIMULACRA2 scores if the formula provides `ssimulacra2`
#   bash c2c-quality-check.sh photo1.jpg photo2.jpg ...
#
# Writes ./c2c-quality-check/index.html and opens it (Safari or Chrome: both display AVIF).
# Encoders: sharp 0.35.5, the version of c2c_images, with its settings (mozjpeg, AVIF effort 3).
set -euo pipefail
[ $# -ge 1 ] || { echo "usage: $0 photo.jpg [...]"; exit 1; }
command -v node >/dev/null || { echo "node is missing: brew install node"; exit 1; }

OUT="$PWD/c2c-quality-check"
TOOL="${TMPDIR:-/tmp}/c2c-quality-check-tool"
mkdir -p "$OUT" "$TOOL"
if [ ! -d "$TOOL/node_modules/sharp" ]; then
  (cd "$TOOL" && npm init -y >/dev/null && npm install --silent sharp@0.35.5)
fi
SSIM=$(command -v ssimulacra2 || true)

cat > "$TOOL/run.js" <<'EOF'
const sharp = require('sharp');
const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');
const [out, ssim, ...files] = process.argv.slice(2);
sharp.cache(false);

// [label, scale: 'full' (original pixels) or 'BI' (1500 px thumbnail), long side or null, encoder, extension]
const box = side => ({ width: side, height: side, fit: 'inside', withoutEnlargement: true });
const VARIANTS = [
  ['today: original stored at 3072 px, JPEG q90', 'full', 3072, i => i.jpeg({ quality: 90, mozjpeg: false, chromaSubsampling: '4:2:0' }), 'jpg'],
  ['full size, AVIF q50', 'full', null, i => i.avif({ quality: 50, effort: 3 }), 'avif'],
  ['full size, AVIF q55', 'full', null, i => i.avif({ quality: 55, effort: 3 }), 'avif'],
  ['full size, AVIF q60', 'full', null, i => i.avif({ quality: 60, effort: 3 }), 'avif'],
  ['full size, AVIF q70', 'full', null, i => i.avif({ quality: 70, effort: 3 }), 'avif'],
  ['full size, AVIF q80', 'full', null, i => i.avif({ quality: 80, effort: 3 }), 'avif'],
  ['full size, mozjpeg q82', 'full', null, i => i.jpeg({ quality: 82, mozjpeg: true }), 'jpg'],
  ['BI today: mozjpeg q82', 'BI', 1500, i => i.jpeg({ quality: 82, mozjpeg: true }), 'jpg'],
  ['BI today: AVIF q55', 'BI', 1500, i => i.avif({ quality: 55, effort: 3 }), 'avif'],
  ['BI AVIF q60', 'BI', 1500, i => i.avif({ quality: 60, effort: 3 }), 'avif'],
  ['BI AVIF q70', 'BI', 1500, i => i.avif({ quality: 70, effort: 3 }), 'avif'],
];

const score = async (refPng, file, w, h) => {
  if (!ssim) return null;
  const png = `${file}.score.png`;
  await sharp(file).resize(w, h, { fit: 'fill' }).png().toFile(png);
  try { return parseFloat(execFileSync(ssim, [refPng, png]).toString()); } catch { return null; } finally { fs.rmSync(png); }
};

(async () => {
  const photos = [];
  for (const src of files) {
    const name = path.parse(src).name.replace(/[^\w-]+/g, '_');
    const dir = path.join(out, name);
    fs.mkdirSync(dir, { recursive: true });
    const orig = path.join(dir, 'original' + path.extname(src).toLowerCase());
    fs.copyFileSync(src, orig);
    // upright, as the site shows it
    const { width: W, height: H } = await sharp(src).autoOrient().toBuffer({ resolveWithObject: true }).then(r => r.info);
    const refFull = path.join(dir, 'ref_full.png');
    const refBI = path.join(dir, 'ref_bi.png');
    await sharp(src).autoOrient().png().toFile(refFull);
    const bi = await sharp(src).autoOrient().resize(box(1500)).png().toFile(refBI);
    const panels = [{ label: 'original as uploaded', scale: 'full', file: path.basename(orig), bytes: fs.statSync(src).size, w: W, h: H }];
    panels.push({ label: 'BI reference (original resized, lossless)', scale: 'BI', file: 'ref_bi.png', bytes: null, w: bi.width, h: bi.height });
    for (const [label, scale, side, enc, ext] of VARIANTS) {
      const file = path.join(dir, label.replace(/[^\w]+/g, '_') + '.' + ext);
      let img = sharp(src).autoOrient();
      if (side) img = img.resize(box(side));
      const t = Date.now();
      await enc(img).toFile(file);
      const ms = Date.now() - t;
      const [rw, rh, ref] = scale === 'full' ? [W, H, refFull] : [bi.width, bi.height, refBI];
      panels.push({ label, scale, file: path.basename(file), bytes: fs.statSync(file).size, ms, w: rw, h: rh, s2: await score(ref, file, rw, rh) });
      process.stdout.write('.');
    }
    photos.push({ name, W, H, panels });
  }
  fs.writeFileSync(path.join(out, 'data.js'), 'const PHOTOS = ' + JSON.stringify(photos) + ';');
  console.log('\n' + path.join(out, 'index.html'));
})();
EOF

cat > "$OUT/index.html" <<'EOF'
<!doctype html><html><head><meta charset="utf-8"><title>c2c quality check</title>
<style>
body{font:14px system-ui,sans-serif;margin:16px;background:#f4f4f4;color:#222}
h2{margin:24px 0 4px}.bar{margin:8px 0}
.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(420px,1fr));gap:10px}
.p{background:#fff;border:1px solid #ccc}.p b{display:block;padding:4px 6px;font-size:13px}
.v{height:340px;overflow:auto;cursor:grab}.v img{display:block}.zoomed .v img{image-rendering:pixelated}
small{color:#666}
</style></head><body>
<h1>c2c quality check</h1>
<p>Drag or scroll inside any panel: all the panels of the same group follow (the same place of the photo).
"Original scale" panels are all shown at the pixels of the original (the 3072 px one is enlarged by the browser:
that is the detail it lost). Zoom applies to every panel. SSIMULACRA2 (optional): 90 very high, 80 high, 70 medium; at original scale, the 3072 px version scores low by construction: it has lost the finest detail.</p>
<div id="app"></div>
<script src="data.js"></script>
<script>
const app = document.getElementById('app');
const kib = b => b == null ? '' : Math.round(b / 1024) + ' KiB';
for (const ph of PHOTOS) {
  app.insertAdjacentHTML('beforeend', `<h2>${ph.name} <small>${ph.W}×${ph.H}</small></h2>`);
  for (const [scale, title] of [['full', 'Original scale (what is stored)'], ['BI', 'BI thumbnail, 1500 px (what visitors see)']]) {
    const sec = document.createElement('section');
    sec.innerHTML = `<div class="bar"><b>${title}</b> — zoom <select><option>1</option><option selected>${scale === 'BI' ? 2 : 1}</option><option>3</option></select></div><div class="grid"></div>`;
    const grid = sec.querySelector('.grid');
    const views = [];
    for (const p of ph.panels.filter(p => p.scale === scale)) {
      const d = document.createElement('div');
      d.className = 'p';
      d.innerHTML = `<b>${p.label} <small>${kib(p.bytes)}${p.s2 != null ? ' · SSIMULACRA2 ' + p.s2.toFixed(1) : ''}${p.ms ? ' · ' + p.ms + ' ms' : ''}</small></b><div class="v"><img src="${ph.name}/${p.file}" data-w="${p.w}" data-h="${p.h}"></div>`;
      grid.append(d);
      views.push(d.querySelector('.v'));
    }
    const zoom = sec.querySelector('select');
    const size = () => { sec.classList.toggle('zoomed', zoom.value > 1); views.forEach(v => { const i = v.firstChild; i.style.width = i.dataset.w * zoom.value + 'px'; i.style.height = i.dataset.h * zoom.value + 'px'; }); };
    zoom.onchange = size; size();
    let lock = false;
    views.forEach(v => {
      v.onscroll = () => { if (lock) return; lock = true; views.forEach(o => { if (o !== v) { o.scrollLeft = v.scrollLeft; o.scrollTop = v.scrollTop; } }); requestAnimationFrame(() => lock = false); };
      let drag = null;
      v.onpointerdown = e => { drag = [e.clientX, e.clientY, v.scrollLeft, v.scrollTop]; v.setPointerCapture(e.pointerId); };
      v.onpointermove = e => { if (drag) { v.scrollLeft = drag[2] - (e.clientX - drag[0]); v.scrollTop = drag[3] - (e.clientY - drag[1]); } };
      v.onpointerup = () => drag = null;
    });
    // start in the middle of the photo
    requestAnimationFrame(() => views.forEach(v => { v.scrollLeft = (v.scrollWidth - v.clientWidth) / 2; v.scrollTop = (v.scrollHeight - v.clientHeight) / 2; }));
    app.append(sec);
  }
}
</script></body></html>
EOF

node "$TOOL/run.js" "$OUT" "$SSIM" "$@"
command -v open >/dev/null && open "$OUT/index.html" || echo "open $OUT/index.html in a browser"
