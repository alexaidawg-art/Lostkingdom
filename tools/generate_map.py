import html
from pathlib import Path
from math import sin,cos,pi
villages=[("Briarwick",450,550),("Moonford",1050,1050),("Ironhollow",2420,440),("Ashmere",510,1650),("Raven's Rest",1900,1370),("Duskvale",2690,1080)]
lands=[("Aurel Crown",1480,370,"castle"),("Wraithwood",650,1120,"relic"),("Hollowstone Ruins",2280,760,"relic"),("Gravefen",1300,1800,"relic"),("Blackspire",2830,1800,"boss")]
roads=[[(1480,370),(1480,610),(1000,610),(450,550)],[(1480,370),(1780,450),(2420,440)],[(1480,610),(1350,890),(1050,1050)],[(450,550),(420,970),(510,1650)],[(1050,1050),(1500,1150),(1900,1370)],[(510,1650),(890,1560),(1300,1800),(1900,1370)],[(2420,440),(2510,680),(2690,1080)],[(1900,1370),(2320,1240),(2690,1080)],[(2690,1080),(2780,1450),(2830,1800)],[(1900,1370),(2360,1640),(2830,1800)]]
s=['<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 960 710" role="img" aria-label="Lost Kingdom map showing six settlements and three Crown Shards">','<rect width="960" height="710" fill="#14282d"/>','<rect x="22" y="78" width="916" height="590" rx="15" fill="#354b3d" stroke="#9e9270" stroke-width="2"/>','<text x="35" y="40" font-family="Georgia,serif" font-size="27" fill="#f0dab0">LOST KINGDOM</text>','<text x="36" y="62" font-family="sans-serif" font-size="13" fill="#acc7b0">Aurel Crown · The six settlements · Blackspire</text>']
def coord(x,y):return 39+x*.275,90+y*.255
for x,y,r,c in [(650,1120,380,"#263e35"),(1300,1800,310,"#465447"),(2830,1800,380,"#634747"),(2400,340,320,"#575d4b")]:
    a,b=coord(x,y);s.append(f'<ellipse cx="{a}" cy="{b}" rx="{r*.275}" ry="{r*.255}" fill="{c}"/>')
for road in roads:
    pts=" ".join(f"{a:.1f},{b:.1f}" for a,b in [coord(*p) for p in road])
    s.append(f'<polyline points="{pts}" fill="none" stroke="#a18c64" stroke-width="6" stroke-linecap="round" stroke-linejoin="round"/>')
for name,x,y in villages:
    a,b=coord(x,y);s.append(f'<rect x="{a-6}" y="{b-6}" width="12" height="12" rx="2" fill="#e4bd78" stroke="#263931" stroke-width="2"/>')
    s.append(f'<text x="{a}" y="{b-14}" text-anchor="middle" font-family="sans-serif" font-size="14" font-weight="bold" fill="#f4e4bf" paint-order="stroke" stroke="#263931" stroke-width="3">{html.escape(name)}</text>')
for name,x,y,k in lands:
    a,b=coord(x,y);c="#83c8ca" if k=="castle" else "#e38a79" if k=="boss" else "#efe0a1"
    if k=="relic":s.append(f'<path d="M {a} {b-9} L {a+7} {b} L {a} {b+9} L {a-7} {b} Z" fill="{c}" stroke="#263931" stroke-width="2"/>')
    else:s.append(f'<path d="M {a-10} {b+8} V {b-8} H {a-5} V {b-14} H {a+5} V {b-8} H {a+10} V {b+8} Z" fill="{c}" stroke="#263931" stroke-width="2"/>')
    s.append(f'<text x="{a}" y="{b+24}" text-anchor="middle" font-family="sans-serif" font-size="14" font-weight="bold" fill="{c}" paint-order="stroke" stroke="#263931" stroke-width="3">{html.escape(name)}</text>')
s.extend(['<text x="35" y="690" fill="#e4bd78" font-family="sans-serif" font-size="13">■  Village</text>','<text x="150" y="690" fill="#83c8ca" font-family="sans-serif" font-size="13">■  Royal castle</text>','<text x="300" y="690" fill="#efe0a1" font-family="sans-serif" font-size="13">◆  Crown Shard</text>','<text x="450" y="690" fill="#e38a79" font-family="sans-serif" font-size="13">■  Enemy castle</text>','<text x="925" y="690" text-anchor="end" fill="#9daea0" font-family="sans-serif" font-size="13">3200 × 2200 world units</text>','</svg>'])
Path(__file__).resolve().parents[1].joinpath("docs/world-map.svg").write_text("\n".join(s)+"\n")
