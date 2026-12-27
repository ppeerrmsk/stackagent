import json,io,sys,collections
S=sys.argv[1]
r=json.load(io.open('data/content/recipes.json',encoding='utf-8'))
cards=json.load(io.open('data/content/cards.json',encoding='utf-8'))
z=json.load(io.open('data/loc/zh.json',encoding='utf-8'))['keys']
tot=collections.Counter(); worlds=0; times=[]
for l in io.open(S,encoding='utf-8',errors='replace'):
    if l.startswith('STATS '):
        worlds+=1
        for k,v in json.loads(l[6:]).items(): tot[k]+=v
did={k[4:]:v for k,v in tot.items() if k.startswith('did:')}
print('世界',worlds)
unused=[k for k in r if did.get(k,0)==0]
print('从没做过的配方 %d/%d:'%(len(unused),len(r)), ' '.join('%s[%s]'%(k,z.get('recipe.%s.name'%k,'')) for k in unused))
top=sorted(did.items(), key=lambda x:-x[1])
print('做得最多:', ' '.join('%s[%s]%d'%(k,z.get('recipe.%s.name'%k,k),v) for k,v in top[:25]))
SPY={'steal','locate','scrub','tip_off','go_dark','smoke_out','launder','launder_bulk','forge_pass','forge_writ','bribe_clerk','network','sell_out','peddle','brief','cross_ref','scrape','identify','abduct','kill','debrief','tamper','scout','dig','withdraw','meet','call_in','word_out','host_dinner','smuggle','run_goods','fake_invoice','launder_antique','descend','anchor','lab_study','muscle','heavy','erase','clean','ev_force','ev_talk'}
TRAIN={'learn','train','spar','live_fire','knife_drill','barracks_drill','course_cqc','course_firearms','write_lesson','toast'}
g=collections.Counter()
for k,v in did.items():
    g['特工的活' if k in SPY else '训练' if k in TRAIN else '买卖' if k in('buy','contract') or k.startswith('ev_') else '盖' if k=='build' else '生产加工']+=v
s=sum(g.values()); print('各类活的次数:', {k:'%d (%.0f%%)'%(v,100*v/s) for k,v in g.most_common()})
print('另外：查问号 %d 次，结案 %d，打据点 %d，挡下来袭 %d，卖出 %d，订单 %d，买 %d，三选一 %d，事件 %d'%(tot['probe'],tot['case'],tot['raid'],tot['repel'],tot['sold'],tot['contract'],tot['buy'],tot['pick:boon'],tot['handled']))
made={k[5:]:v for k,v in tot.items() if k.startswith('made:')}
never=[t for t,c in cards.items() if c.get('kind') in('resource','equipment','intel') and made.get(t,0)==0]
print('整局从没到手过的卡:', ' '.join('%s[%s]'%(t,z.get('card.%s.name'%t,'')) for t in never))
print('不在表里的活:', {k:v for k,v in did.items() if k not in r and v>0})
