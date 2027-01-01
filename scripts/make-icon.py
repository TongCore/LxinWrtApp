import zlib, struct, os, json
W=H=1024
px=bytearray(W*H*3)
def setp(x,y,r,g,b):
    if 0<=x<W and 0<=y<H:
        i=(y*W+x)*3; px[i:i+3]=bytes((r,g,b))
for y in range(H):
    for x in range(W): setp(x,y,24,24,27)
def rect(x0,y0,x1,y1,c):
    for y in range(y0,y1):
        for x in range(x0,x1): setp(x,y,*c)
def line(x0,y0,x1,y1,w,c):
    steps=max(abs(x1-x0),abs(y1-y0))
    for i in range(steps+1):
        x=x0+(x1-x0)*i//steps; y=y0+(y1-y0)*i//steps
        rect(x-w//2,y-w//2,x+w//2,y+w//2,c)
def circle(cx,cy,r,c):
    for y in range(cy-r,cy+r):
        for x in range(cx-r,cx+r):
            if (x-cx)**2+(y-cy)**2<=r*r: setp(x,y,*c)
line(360,560,300,300,36,(255,255,255)); line(664,560,724,300,36,(255,255,255))
rect(212,560,812,760,(255,255,255))
circle(322,662,22,(16,185,129)); circle(452,662,22,(24,24,27)); circle(582,662,22,(24,24,27))
raw=b''.join(b'\x00'+bytes(px[y*W*3:(y+1)*W*3]) for y in range(H))
def chunk(t,d): return struct.pack('>I',len(d))+t+d+struct.pack('>I',zlib.crc32(t+d)&0xffffffff)
png=b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',W,H,8,2,0,0,0))+chunk(b'IDAT',zlib.compress(raw))+chunk(b'IEND',b'')
base=os.path.join(os.path.dirname(__file__),'..','LxinWrtApp','Assets.xcassets')
iconset=os.path.join(base,'AppIcon.appiconset')
os.makedirs(iconset,exist_ok=True)
open(os.path.join(base,'Contents.json'),'w').write(json.dumps({"info":{"author":"xcode","version":1}}))
open(os.path.join(iconset,'Contents.json'),'w').write(json.dumps({"images":[{"filename":"icon-1024.png","idiom":"iphone","scale":"1x","size":"1024x1024"},{"filename":"icon-1024.png","idiom":"ios-marketing","scale":"1x","size":"1024x1024"}],"info":{"author":"xcode","version":1}}))
out=os.path.join(iconset,'icon-1024.png')
open(out,'wb').write(png); print('icon',len(png))
