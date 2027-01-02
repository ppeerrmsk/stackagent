import json,sys,glob,statistics as st,math,collections
sys.stdout.reconfigure(encoding='utf-8')
B='<临时目录>/arms/'
def load(n):
    r=[]
    for f in glob.glob(B+n+'_[0-9]*.log'):
        for l in open(f,encoding='utf-8',errors='replace'):
            if l.startswith('LAB {'): r.append(json.loads(l[4:]))
    return sorted(r,key=lambda g:(g['seed'],g['run']))
IN=["$job","$account","$sale","$ransom","$offload","$income","$case","$washed","$fake","$buzz"]
def row(n):
    g=load(n); N=len(g)
    if not N: return n+' 空'
    t=lambda k:sum(x['tale'].get(k,0) for x in g)
    m=lambda f:sum(f(x) for x in g)/N
    mins=sum(x['min'] for x in g); L=max(1,t('_looks'))
    w=sum(x['res']=='win' for x in g); wm=[x['min'] for x in g if x['res']=='win']
    return ' | '.join([n,f"{w}/{N}",f"卡住{sum(x['res']=='' for x in g)}",f"赢时{st.mean(wm) if wm else 0:.0f}分",f"进{sum(t(k) for k in IN)/mins:.2f}/分",f"末{m(lambda x:x['cash']):.0f}",f"手{sum(x['acts'] for x in g)/mins:.1f}/分",f"桌{t('_desk')/L:.0f}张{t('_piles')/L:.0f}摞",f"人{m(lambda x:x['tale'].get('_people',0)):.1f}闲{t('_idle')/L:.1f}",f"自干{t('_run')/L:.2f}家 做成{t('auto_done')/N:.0f} 停工{100*t('auto_idle')/max(1,t('auto_dt')):.0f}%",f"并{t('joined')/N:.1f}",f"紧{100*t('_tight')/max(1,sum(x['sweeps'] for x in g)):.0f}%",f"有来人{100*t('_hunted')/L:.0f}%",f"进攻{t('raids')/N:.1f}",f"养{t('$keep')/N:.0f} 欠{t('keep_unpaid')/N:.1f}"])
for n in sys.argv[1:]: print(row(n))
