"""Sample actual V6B authoring mesh; fail if any clip penetrates or exceeds reach/slip tolerance."""
import sys,json
from pathlib import Path
import numpy as np
sys.path.insert(0,str(Path(sys.argv[1]).resolve()))
import completed as c
E=np.unique(np.sort(c.F[:,[[0,1],[1,2],[2,0]]].reshape(-1,2),axis=1),axis=0)
def check(mode,phase=0):
    terrain=mode.startswith("step");gait=mode.split("_")[-1] if terrain else mode
    direction=mode.split("_")[1] if terrain else None
    dt=c.BOUND[gait][0] if gait in c.BOUND else {"idle":4,"listen":4,"graze":6,"death":1.6}[gait]
    samples=np.linspace(-1.2,1.2,81) if terrain else np.linspace(0,dt,61)
    pen=reach=slip=0.;prev=ps=None
    for x in samples:
        if terrain:
            v,g,tr,ft,st,e,edges=c.terrain(x,gait,direction,phase)
            h=.2*(v[:,0]>=edges[0] if direction=="up" else v[:,0]<edges[0])
            aa,bb=v[E[:,0]],v[E[:,1]];cut=(aa[:,0]-edges[0])*(bb[:,0]-edges[0])<0;aa,bb=aa[cut],bb[cut]
            ep=.2-np.min(aa[:,2]+(bb[:,2]-aa[:,2])*(edges[0]-aa[:,0])/(bb[:,0]-aa[:,0])) if len(aa) else 0.
        else:
            v,g,tr,ft,st,e=c.solve(x,gait);h=0.;ep=0.
        pen=max(pen,float(np.max(h-v[:,2])),float(ep));reach=max(reach,float(np.max(e)))
        if prev is not None:
            for i,(_,_,b) in enumerate(c.legs):
                if ps[i] and st[i]:slip=max(slip,float(np.max(np.linalg.norm(v[c.B==b]-prev[c.B==b],axis=1))))
        prev=v;ps=st
    return {"penetration_m":pen,"reach_m":reach,"stance_slip_m":slip}
if __name__=="__main__":
    report={}
    for name in ("idle","listen","walk","hop","run","flee","graze","death"):
        report[name]=check(name);print(name,report[name],flush=True)
    for gait in c.BOUND:
        for direction in ("up","down"):
            name=f"step_{direction}_{gait}"
            variants=[(phase,check(name,phase)) for phase in np.arange(0,1,.125)]
            phase,metrics=min(variants,key=lambda p:max(p[1].values()))
            report[name]={"phase":float(phase),**metrics};print(name,report[name],flush=True)
    bad=[k for k,v in report.items() if max(v[x] for x in ("penetration_m","reach_m","stance_slip_m"))>=.001]
    print(json.dumps({"clips":report,"blocked":bad}))
    sys.exit(1 if bad else 0)
