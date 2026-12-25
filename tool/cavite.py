"""Build local download cells and an overview from the CALABARZON pack."""
import gzip,hashlib,json,struct,sys
from pathlib import Path
out=Path(sys.argv[1])
raw=(out/'calabarzon.gmap').read_bytes()
start=4+struct.unpack_from('<I',raw)[0]
header=json.loads(raw[4:start])
roads=[]
regions=[]
for j in range(5):
    for i in range(5):
        west,south=12067+8*i,1440-8*j
        def inside(x,y):
            return west<=x*100<west+8 and south<=y*100<south+8
        index={}
        payload=bytearray()
        names={}
        for key,(offset,size) in header['index'].items():
            x,y=map(int,key.split(','))
            if not inside((x+.5)/100,(y+.5)/100):continue
            block=raw[start+offset:start+offset+size]
            index[key]=[len(payload),size]
            payload.extend(block)
            for row in json.loads(gzip.decompress(block)):
                if row[1] and row[0]>0:names.setdefault(row[1],row[2:4])
                if row[0]>=3:
                    a,b,c,d=row[2],row[3],row[-2],row[-1]
                    roads.append([round((a-12067000)/40),round((1448000-b)/40),round((c-12067000)/40),round((1448000-d)/40)])
        if not index:continue
        stations=[s for s in header['stations'] if inside(s[1],s[2])]
        h=json.dumps(dict(index=index,streets=names,stations=stations),separators=(',',':')).encode()
        data=struct.pack('<I',len(h))+h+payload
        code=chr(65+j)+str(i+1)
        name='Trece Martires' if code=='C3' else 'Cavite '+code
        path=Path('assets/trece.bin') if code=='C3' else out/('cavite'+code+'.gmap')
        path.write_bytes(data)
        regions.append(f"(name:'{name}',id:'cavite{code}',detail:'{code}',size:{len(data)},digest:'{hashlib.sha256(data).hexdigest()}'),")
        print(code,len(index),len(data))
Path('assets/cavite.json').write_text(json.dumps(roads,separators=(',',':')))
Path('lib/cavite.dart').write_text("import 'regions.dart';\nconst cavite = <Region>[\n"+'\n'.join(regions)+"\n];\n")
