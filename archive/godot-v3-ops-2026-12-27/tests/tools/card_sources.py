import json,io,sys,collections
D='data/content/'
def J(n): return json.load(io.open(D+n+'.json',encoding='utf-8'))
cards=J('cards'); rec=J('recipes'); off=J('offers'); ev=J('events'); boons=J('boons'); tun=J('tuning'); ch=J('chapters'); fac=J('factions')
src=collections.defaultdict(set); sink=collections.defaultdict(set)
for k,r in rec.items():
    for t in r.get('out',{}): src[t].add('配方:'+k)
    for t in list(r.get('in',{}))+list(r.get('need',{})): sink[t].add('配方:'+k)
for k,o in off.items():
    if o.get('kind')=='contract' or 'want' in o:
        for t in o.get('want',{}): sink[t].add('订单:'+k)
        for t in (o.get('pay') if isinstance(o.get('pay'),dict) else {}) : src[t].add('订单:'+k)
    if 'card' in o: src[o['card']].add('报价:'+k)
for k,e in ev.items():
    for j in e['jobs']:
        for t in j.get('out',{}): src[t].add('事件:'+k)
        for t in j.get('in',{}): sink[t].add('事件:'+k)
for k,b in boons.items():
    for t in b.get('gives',{}): src[t].add('三选一:'+k)
for k,c in ch.items():
    for t in c.get('grant',{}): src[t].add('章节:'+k)
for k,m in tun.get('mark_jobs',{}).items():
    for t in m['out']: src[t].add('下手:'+k)
for k,c in tun.get('plan_cost',{}).items():
    for t in c: sink[t].add('图纸:'+k)
for k,f in fac.items():
    for t in f.get('loot',{}): src[t].add('战利品:'+k)
print(json.dumps(list(off.items())[0],ensure_ascii=False)); print(json.dumps([o for o in off.values() if 'want' in o or o.get('kind')=='contract'][:1],ensure_ascii=False))
rows=[]
for t,c in cards.items():
    kind=c.get('kind'); 
    if kind not in('resource','equipment','intel','fund','right'): continue
    uses=[]
    if 'use' in c: uses.append('消耗')
    if 'sell' in c: uses.append('卖')
    if kind=='equipment': uses.append('装备')
    rows.append((t,kind,len(src[t]),len(sink[t]),uses,sorted(src[t])[:3],sorted(sink[t])[:3]))
print('--- 没有来源 ---'); [print(r[0],r[1]) for r in rows if r[2]==0]
print('--- 没有去处（不是装备、不能用、不能卖、没配方订单要它）---'); [print(r[0],r[1],r[5]) for r in rows if r[3]==0 and not r[4]]
print('--- 只有一个去处 ---'); [print(r[0],r[6]) for r in rows if r[3]==1 and not r[4]]
print(len(rows),'种东西',len(rec),'配方')
