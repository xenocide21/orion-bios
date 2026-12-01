#!/usr/bin/env python3
"""modcmp.py ORION.json GAMES.json: which game imports Orion can't satisfy.
A game library export wins unless Orion keeps its own module across the IOP reboot."""
import json, sys
# ps2sdk SIO2MAN renames its second table 'sio2man1' to 'sio2man' when it registers it
ALIAS={'sio2man1':'sio2man'}
KEEP={'sysmem','loadcore','intrman','timrman','dmacman','romdrv','sifman'}
orion=list(json.load(open(sys.argv[1])).values())[0]; games=json.load(open(sys.argv[2]))
def exports(res):
    e={}
    for r in res:
        if r['kind']=='exp':
            lib=ALIAS.get(r['lib'],r['lib'])
            k=(lib,r['ver']>>8); cur=e.get(k)
            if not cur or r['count']>cur['count']: e[k]=r
    return e
oe=exports(orion)
summary={}
for g,res in games.items():
    ge=exports(res)
    seen={}
    for r in res:
        if r['kind']!='imp': continue
        key=(r['lib'],r['ver']>>8)
        seen.setdefault(key,{'ords':set(),'where':set()}); seen[key]['ords'].update(r['ords']); seen[key]['where'].add(r['where'])
    print('==',g)
    for (lib,maj),v in sorted(seen.items()):
        gany=any(k[0]==lib for k in ge); oany=any(k[0]==lib for k in oe)
        gx=ge.get((lib,maj)); ox=oe.get((lib,maj))
        prov = ox if (lib in KEEP or not gany) else gx
        if prov is None and (gany if lib not in KEEP and gany else oany):
            have=sorted('%d.%d'%(k[1],(ge if gany and lib not in KEEP else oe)[k]['ver']&255) for k in (ge if gany and lib not in KEEP else oe) if k[0]==lib)
            print('  %-10s v%d.x  MAJOR VERSION: only %s available'%(lib,maj,have)); continue
        who = 'orion' if prov is ox else 'game'
        mx=max(v['ords'])
        if prov is None:
            msg='NOT EXPORTED by anyone'
        elif prov['ver']>>8!=maj:
            msg='MAJOR VERSION %d.%d vs import %d (%s)'%(prov['ver']>>8,prov['ver']&255,maj,who)
        elif mx>=prov['count']:
            miss=sorted(o for o in v['ords'] if o>=prov['count'])
            msg='ORDINALS %s beyond %s count %d (%s)'%(miss,lib,prov['count'],who)
        else: continue
        w=sorted(v['where'])
        summary.setdefault((lib,maj,msg.split(' (')[0] if 'NOT' in msg else msg),[]).append(g[:24])
        print('  %-10s v%d.x  %s   <- %s%s'%(lib,maj,msg,', '.join(w[:3]),' ...' if len(w)>3 else ''))
