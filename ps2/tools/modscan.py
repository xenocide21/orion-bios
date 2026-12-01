#!/usr/bin/env python3
"""modscan.py: list IOP library imports/exports found in game discs or a ROM.
Metadata only (library name, version, ordinal numbers); no module bytes are written.
usage: modscan.py OUT.json FILE.iso|ROM.bin ...   (files ending .bin are scanned whole)"""
import sys, struct, json, os
IMP, EXP = 0x41e00000, 0x41c00000
def ok_name(b): return b and all(48<=c<123 or c==95 for c in b)
def relocs_for(data, pos):
    """Find the ELF module holding file offset pos; return the set of file offsets that carry an
    R_MIPS_32 relocation in it, or None if it isn't a parseable ELF."""
    e=data.rfind(b'\x7fELF',0,pos+1)
    if e<0 or e+52>len(data): return None
    try:
        shoff,=struct.unpack_from('<I',data,e+32); shentsize,shnum=struct.unpack_from('<HH',data,e+46)
        secs=[struct.unpack_from('<IIIIIIIIII',data,e+shoff+k*shentsize) for k in range(shnum)]
    except struct.error: return None
    out=set()
    for sh in secs:
        if sh[1]!=9: continue                       # SHT_REL
        tgt=secs[sh[7]] if sh[7]<len(secs) else None  # sh_info = section relocated
        if not tgt: continue
        for k in range(sh[5]//8):
            try: off,info=struct.unpack_from('<II',data,e+sh[4]+k*8)
            except struct.error: break
            if info&0xff==2: out.add(e+tgt[4]+(off-tgt[3]))   # file pos of the word
    return out
def scan(data, where, res, bound=None):
    bound=bound or len(data)
    for magic, kind in ((IMP,'imp'),(EXP,'exp')):
        pat=struct.pack('<I',magic); i=data.find(pat)
        while i>=0:
            if i%4==0 and i+20<=len(data):
                ver,mode=struct.unpack_from('<HH',data,i+8); raw=data[i+12:i+20]
                name=raw.split(b'\0',1)[0]
                if ok_name(name) and raw[len(name):]==b'\0'*(8-len(name)):
                    j=i+20; ords=[]
                    if kind=='imp':
                        while j+8<=len(data):
                            a,b=struct.unpack_from('<II',data,j)
                            if a==0x03e00008 and b>>16==0x2400: ords.append(b&0xffff); j+=8
                            else: break
                        if ords: res.append(dict(kind='imp',lib=name.decode(),ver=ver,ords=sorted(set(ords)),where=where))
                    else:
                        n=0; rel=relocs_for(data,i)
                        if rel:                    # exact: an entry is a word the loader relocates
                            while j+4<=len(data) and n<512 and j in rel: n+=1; j+=4
                            if n: res.append(dict(kind='exp',lib=name.decode(),ver=ver,count=n,where=where,exact=True))
                            i=data.find(pat,i+4); continue
                        while j+4<=len(data) and n<512:
                            w,=struct.unpack_from('<I',data,j)
                            # unrelocated files: slots 0-3 may hold offset 0; the table ends at a 0 after them
                            if w==0 and n>=4:
                                # a 0 can also be a function at offset 0: keep going only if a
                                # plausible code offset follows
                                nx=struct.unpack_from('<I',data,j+4)[0] if j+8<=len(data) else 0
                                if not nx or nx&3 or nx>=bound: break
                            if w&3: break
                            n+=1; j+=4
                        if n>=1: res.append(dict(kind='exp',lib=name.decode(),ver=ver,count=n,where=where))
            i=data.find(pat,i+4)
def iso_files(path):
    f=open(path,'rb')
    def sec(n,c=1): f.seek(n*2048); return f.read(2048*c)
    pvd=sec(16); out=[]
    def walk(rec,p,depth=0):
        lba,=struct.unpack('<I',rec[2:6]); size,=struct.unpack('<I',rec[10:14])
        d=sec(lba,(size+2047)//2048); i=0
        while i<size:
            l=d[i]
            if l==0: i=(i//2048+1)*2048; continue
            r=d[i:i+l]; nm=r[33:33+r[32]]
            if nm not in (b'\0',b'\1'):
                n=nm.decode('latin1').split(';')[0]; flb,=struct.unpack('<I',r[2:6]); fsz,=struct.unpack('<I',r[10:14])
                if r[25]&2:
                    if depth<8: walk(r,p+'/'+n,depth+1)
                else: out.append((flb,fsz,p+'/'+n))
            i+=l
    walk(pvd[156:190],'')
    return f,out
allres={}
for path in sys.argv[2:]:
    res=[]
    if path.lower().endswith('.bin'):
        scan(open(path,'rb').read(), '', res, 0x60000)
    else:
        f,files=iso_files(path)
        for lba,size,name in files:
            if size>16*1024*1024 or size<64: continue
            f.seek(lba*2048); scan(f.read(size), name, res)
    allres[os.path.basename(path)]=res
    print(os.path.basename(path), sum(r['kind']=='imp' for r in res),'import tables', sum(r['kind']=='exp' for r in res),'export tables', file=sys.stderr)
json.dump(allres, open(sys.argv[1],'w'), indent=0)
