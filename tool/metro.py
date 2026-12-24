import gzip
import json
import sqlite3
import struct
import sys
from collections import defaultdict
from pathlib import Path

# Independent compressed cells allow offline rendering without loading every street.
regions = {
    'metro': (120.90, 14.32, 121.24, 14.88),
    'bulacan': (120.50, 14.63, 121.40, 15.40),
    'calabarzon': (120.40, 13.10, 123.05, 15.10),
}
region = sys.argv[3] if len(sys.argv)>3 else 'metro'
west, south, east, north = regions[region]
left, bottom, right, top = [round(n*100) for n in regions[region]]
db = sqlite3.connect(Path(sys.argv[1]).resolve().as_uri() + '?mode=ro', uri=True)
cells = defaultdict(list)
names = {}
fuel = []
levels = {'motorway':4,'trunk':4,'primary':3,'secondary':3,'tertiary':2,
          'residential':1,'unclassified':1,'living_street':1,'service':0}
def geometry(blob):
    flags=blob[3]
    offset=8+[0,32,48,48,64][(flags>>1)&7]
    tag=struct.unpack_from('<I',blob,offset+1)[0]
    if tag==1:
        yield [struct.unpack_from('<dd',blob,offset+5)]
    if tag==2:
        count=struct.unpack_from('<I',blob,offset+5)[0]
        yield list(struct.iter_unpack('<dd',blob[offset+9:offset+9+16*count]))
    if tag==5:
        count=struct.unpack_from('<I',blob,offset+5)[0]
        pos=offset+9
        for _ in range(count):
            size=struct.unpack_from('<I',blob,pos+5)[0]
            yield list(struct.iter_unpack('<dd',blob[pos+9:pos+9+size*16]))
            pos+=9+size*16

def rows(keyword):
    tables=db.execute('select table_name,column_name from gpkg_geometry_columns').fetchall()
    table,col=next((name,c) for name,c in tables if keyword in name and '_a_' not in name)
    return db.execute(f'SELECT fclass,name,{col} FROM "{table}"')

for kind,name,blob in rows('roads'):
    base=kind.removesuffix('_link')
    if base not in levels: continue
    for coords in geometry(blob):
        if len(coords)<2: continue
        x,y=coords[0]
        if not (west-.03<x<east+.03 and south-.03<y<north+.03):continue
        coords=[(round(x*100000),round(y*100000)) for x,y in coords]
        tile=None
        for a,b in zip(coords,coords[1:]):
            key=((a[0]+b[0])//2000,(a[1]+b[1])//2000)
            if not (left<=key[0]<right and bottom<=key[1]<top): continue
            if name and levels[base]>0:
                names.setdefault(name,[(a[0]+b[0])//2,(a[1]+b[1])//2])
            if key!=tile:
                line=[levels[base],name or '',*a]
                cells[key].append(line)
                tile=key
            line.extend(b)
for kind,name,blob in rows('traffic'):
    if kind!='fuel':continue
    for coords in geometry(blob):
        x,y=coords[0]
        if not (west<=x<east and south<=y<north):continue
        fuel.append([name or 'Fuel station',round(x,6),round(y,6)])
for name,blob in db.execute("SELECT name,geom from gis_osm_traffic_a_free WHERE fclass='fuel'"):
    if (blob[3]>>1)&7 != 1:continue
    low,high,bottom,top=struct.unpack_from('<dddd',blob,8)
    x,y=(low+high)/2,(bottom+top)/2
    if west<=x<east and south<=y<north:
        fuel.append([name or 'Fuel station',round(x,6),round(y,6)])
assert len(cells)>100 and len(names)>1000
index={}
payload=bytearray()
for (x,y),lines in cells.items():
    block=gzip.compress(json.dumps(lines,separators=(',',':')).encode(),compresslevel=4,mtime=0)
    index[f'{x},{y}']=[len(payload),len(block)]
    payload.extend(block)
header=json.dumps(dict(index=index,stations=fuel,streets=names,bounds=[west,south,east,north]),separators=(',',':')).encode()
Path(sys.argv[2]).write_bytes(struct.pack('<I',len(header))+header+payload)
print(len(index),'cells',len(names),'street names',len(fuel),'stations',len(payload),'bytes')
