#!/usr/bin/env python3
"""Bundle exact, unmodified chess engine assets for offline practice."""
import base64, hashlib, json, subprocess, tarfile, tempfile
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
DEST = ROOT / 'ChessPractice'
# The npm registry integrity is also checked by npm; these SHA-1 values pin the published archives.
PACKAGES = [('stockfish@19.0.2', 'stockfish-19.0.2.tgz', 'da072f6e74474a29e980e210e50cd1fd9d26098e'), ('chess.js@1.4.0', 'chess.js-1.4.0.tgz', 'edc1439492d1a0d7f530ba72b2b5398baece28a1')]
def run(cache):
    archives = []
    for spec, name, digest in PACKAGES:
        path = cache / name
        if not path.is_file():
            subprocess.run(['npm','pack',spec,'--ignore-scripts','--pack-destination',str(cache)], check=True)
        if hashlib.sha1(path.read_bytes()).hexdigest() != digest:
            raise SystemExit(f'Archive checksum mismatch: {name}')
        archives.append(path)
    def read(archive, name):
        with tarfile.open(archive) as t:
            f=t.extractfile('package/'+name)
            if f is None: raise ValueError(name)
            return f.read()
    DEST.mkdir(exist_ok=True)
    engine, chess = archives
    js=read(engine,'bin/stockfish-19-lite-single.js')
    wasm=read(engine,'bin/stockfish-19-lite-single.wasm')
    # Blob workers let the app run fully offline under WKWebView file loading.
    payload={'js':base64.b64encode(js).decode(), 'wasm':base64.b64encode(wasm).decode()}
    (DEST/'engine-data.js').write_text('window.stockfishAssets = '+json.dumps(payload,separators=(',',':'))+';\n')
    (DEST/'chess-lib.js').write_bytes(b'(function(){ const exports = {};\n'+read(chess,'dist/cjs/chess.js')+b'\nwindow.Chess=exports.Chess;})();\n')
    (DEST/'Stockfish-GPL-3.0.txt').write_bytes(read(engine,'Copying.txt'))
    (DEST/'chess.js-LICENSE.txt').write_bytes(read(chess,'LICENSE'))
    print('Prepared pinned Stockfish 19 Lite single-threaded and chess.js 1.4.0')
if __name__ == '__main__':
    import sys
    if len(sys.argv)>1: run(Path(sys.argv[1]).resolve())
    else:
        with tempfile.TemporaryDirectory() as d: run(Path(d))
