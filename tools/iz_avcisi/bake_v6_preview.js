"use strict";
// Exact C05 V6 authoring-to-native preview conversion; no gameplay admission.
function bake(raw){
 const assert=(ok,msg)=>{if(!ok)throw Error(msg)},v=new DataView(raw.buffer,raw.byteOffset,raw.byteLength),ascii=s=>Uint8Array.from(s,c=>c.charCodeAt(0)),concat=xs=>{let b=new Uint8Array(xs.reduce((a,x)=>a+x.length,0)),o=0;for(let x of xs){b.set(x,o);o+=x.length}return b};
 assert(v.getUint32(0,true)===0x46546c67&&v.getUint32(4,true)===2&&v.getUint32(8,true)===raw.length,"glb header");
 const n=v.getUint32(12,true),j=JSON.parse(Array.from(raw.slice(20,20+n),x=>String.fromCharCode(x)).join("")),base=28+n;
 function acc(i){const a=j.accessors[i],b=j.bufferViews[a.bufferView],k={SCALAR:1,VEC2:2,VEC3:3,VEC4:4,MAT4:16}[a.type],bytes={5126:4,5123:2,5125:4}[a.componentType],off=base+(b.byteOffset||0)+(a.byteOffset||0);assert(k&&bytes&&!a.sparse&&(!b.byteStride||b.byteStride===k*bytes),"accessor layout");const out=[];for(let m=0;m<a.count*k;m++){let p=off+m*bytes;out.push(a.componentType===5126?v.getFloat32(p,true):a.componentType===5123?v.getUint16(p,true):v.getUint32(p,true))}assert(out.every(Number.isFinite),"nonfinite accessor");return out}
 const prim=j.meshes[0].primitives[0],attr=prim.attributes,positions=acc(attr.POSITION),normals=acc(attr.NORMAL),uv=acc(attr.TEXCOORD_0),joints=acc(attr.JOINTS_0),weights=acc(attr.WEIGHTS_0),idx=acc(prim.indices),count=positions.length/3,K=38;
 assert(count===17322&&idx.length===17322&&j.meshes.length===1&&j.meshes[0].primitives.length===1&&j.materials.length===1&&j.animations.length===11,"approved mesh counts");
 assert(uv.length===count*2&&joints.length===count*4&&weights.length===count*4&&normals.length===positions.length,"array lengths");
 for(let i=0;i<count;i++){assert(Math.abs(weights.slice(i*4,i*4+4).reduce((a,b)=>a+b,0)-1)<1e-5,"weight sum");assert(joints.slice(i*4,i*4+4).every(k=>k>=0&&k<K),"joint index")}
 assert(idx.every(x=>x>=0&&x<count),"index range");for(let i=0;i<idx.length;i+=3){let z=idx[i+1];idx[i+1]=idx[i+2];idx[i+2]=z}
 const skin=j.skins[0],names=skin.joints.map(i=>j.nodes[i].name),map=new Map(skin.joints.map((i,k)=>[i,k])),parents=Array(K).fill(-1),rest=skin.joints.map(i=>j.nodes[i].translation||[0,0,0]);
 for(let k=0;k<K;k++)for(let i of j.nodes[skin.joints[k]].children||[])if(map.has(i))parents[map.get(i)]=k;
 const add=(a,b)=>a.map((x,i)=>x+b[i]),sub=(a,b)=>a.map((x,i)=>x-b[i]),globalRest=rest.map((p,i)=>{assert(parents[i]<i,"bone order");return p.slice()});for(let k=0;k<K;k++)if(parents[k]>=0)globalRest[k]=add(globalRest[parents[k]],rest[k]);
 const ib=acc(skin.inverseBindMatrices);for(let k=0;k<K;k++){const expected=[1,0,0,0,0,1,0,0,0,0,1,0,...globalRest[k].map(x=>-x),1];assert(expected.every((x,i)=>Math.abs(x-ib[16*k+i])<1e-6),"inverse bind")}
 const pngView=j.bufferViews[j.images[0].bufferView],png=raw.slice(base+(pngView.byteOffset||0),base+(pngView.byteOffset||0)+pngView.byteLength),pv=new DataView(png.buffer,png.byteOffset,png.byteLength);assert(pv.getUint32(16)===512&&pv.getUint32(20)===512,"texture dimensions");assert(!j.materials[0].normalTexture,"normal texture");
 const qmul=(a,b)=>[a[3]*b[0]+a[0]*b[3]+a[1]*b[2]-a[2]*b[1],a[3]*b[1]-a[0]*b[2]+a[1]*b[3]+a[2]*b[0],a[3]*b[2]+a[0]*b[1]-a[1]*b[0]+a[2]*b[3],a[3]*b[3]-a[0]*b[0]-a[1]*b[1]-a[2]*b[2]];
 const qrot=(q,p)=>{let [x,y,z,w]=q,[a,b,c]=p,tx=2*(y*c-z*b),ty=2*(z*a-x*c),tz=2*(x*b-y*a);return[a+w*tx+y*tz-z*ty,b+w*ty+z*tx-x*tz,c+w*tz+x*ty-y*tx]};
 const poses=[],clips={},fixture=[],sampleIndices=Array.from({length:17},(_,i)=>Math.round(i*(count-1)/16)),lo=[Infinity,Infinity,Infinity],hi=[-Infinity,-Infinity,-Infinity];
 const unique=[],seen=new Set();for(let i=0;i<count;i++){let key=[...positions.slice(i*3,i*3+3),...joints.slice(i*4,i*4+4),...weights.slice(i*4,i*4+4)].join(",");if(!seen.has(key)){seen.add(key);unique.push(i)}}
 for(let a of j.animations){
  const ts=acc(a.samplers[0].input),N=ts.length,duration=ts[N-1],start=poses.length/(K*7),tracks=Array.from({length:K},()=>({}));
  assert(ts[0]===0&&duration>0&&ts.every((x,i)=>Math.abs(x-duration*i/(N-1))<1e-5),"uniform time grid");
  for(let c of a.channels){let s=a.samplers[c.sampler],k=map.get(c.target.node),path=c.target.path;assert(k!==undefined&&["translation","rotation"].includes(path)&&s.input===a.samplers[0].input&&(s.interpolation||"LINEAR")==="LINEAR","track contract");tracks[k][path]=acc(s.output)}
  clips[a.name.toLowerCase()]={start,count:N,duration,loop:["Idle","Walk","Run"].includes(a.name)};
  for(let f=0;f<N;f++){const gp=[],gq=[];for(let k=0;k<K;k++){let p=tracks[k].translation.slice(f*3,f*3+3),q=tracks[k].rotation.slice(f*4,f*4+4),qn=Math.hypot(...q);assert(p.length===3&&q.length===4&&Math.abs(qn-1)<1e-4,"local track");q=q.map(x=>x/qn);poses.push(...p,...q);let parent=parents[k];gp.push(parent<0?p:add(gp[parent],qrot(gq[parent],p)));gq.push(parent<0?q:qmul(gq[parent],q))}
   function point(i){let p=positions.slice(i*3,i*3+3),o=[0,0,0];for(let l=0;l<4;l++){let k=joints[i*4+l],w=weights[i*4+l];if(!w)continue;let q=add(qrot(gq[k],sub(p,globalRest[k])),gp[k]);for(let d=0;d<3;d++)o[d]+=q[d]*w}return o}
   for(let i of unique){let p=point(i);for(let d=0;d<3;d++){lo[d]=Math.min(lo[d],p[d]);hi[d]=Math.max(hi[d],p[d])}}
   if(f===0||f===Math.floor(N/2)||f===N-1)fixture.push({clip:a.name.toLowerCase(),t:ts[f],points:sampleIndices.map(point)});
  }
 }
 const frames=poses.length/(K*7);const manifest={version:1,source_sha256:"39288c756f1af12fbe1dc56af60bbf6e7a5be78df967500a2e723560b86266d3",vertices:count,triangles:5774,bones:K,names,parents,rest,frames,clips,bounds_min:lo.map(x=>x-.12),bounds_max:hi.map(x=>x+.12),fixture:{indices:sampleIndices,samples:fixture}};
 function pack(values,int=false){let b=new Uint8Array(values.length*4),d=new DataView(b.buffer);for(let i=0;i<values.length;i++){if(int)d.setInt32(i*4,values[i],true);else d.setFloat32(i*4,values[i],true)}return b}
 const entries={"manifest.json":ascii(JSON.stringify(manifest)),"positions.f32":pack(positions),"normals.f32":pack(normals),"uv.f32":pack(uv),"joints.i32":pack(joints,true),"weights.f32":pack(weights),"indices.i32":pack(idx,true),"poses.f32":pack(poses),"skin.png":png};
 const crcTable=Array.from({length:256},(_,i)=>{let c=i;for(let j=0;j<8;j++)c=(c>>>1)^((c&1)?0xedb88320:0);return c>>>0});
 function crc(b){let c=0xffffffff;for(let x of b)c=(c>>>8)^crcTable[(c^x)&255];return(c^0xffffffff)>>>0}
 const locals=[],central=[];let offset=0;for(let [name,data] of Object.entries(entries)){const nm=ascii(name),c=crc(data),h=new Uint8Array(30),d=new DataView(h.buffer);d.setUint32(0,0x04034b50,true);d.setUint16(4,20,true);d.setUint32(14,c,true);d.setUint32(18,data.length,true);d.setUint32(22,data.length,true);d.setUint16(26,nm.length,true);locals.push(h,nm,data);const ch=new Uint8Array(46),cd=new DataView(ch.buffer);cd.setUint32(0,0x02014b50,true);cd.setUint16(4,20,true);cd.setUint16(6,20,true);cd.setUint32(16,c,true);cd.setUint32(20,data.length,true);cd.setUint32(24,data.length,true);cd.setUint16(28,nm.length,true);cd.setUint32(42,offset,true);central.push(ch,nm);offset+=h.length+nm.length+data.length}
 const c=concat(central),end=new Uint8Array(22),ed=new DataView(end.buffer);ed.setUint32(0,0x06054b50,true);ed.setUint16(8,Object.keys(entries).length,true);ed.setUint16(10,Object.keys(entries).length,true);ed.setUint32(12,c.length,true);ed.setUint32(16,offset,true);
 return{zip:concat([...locals,c,end]),manifest,unique:unique.length};
}
const fs=require("node:fs"),crypto=require("node:crypto"),path=require("node:path");
const src=fs.readFileSync(process.argv[2]||path.join(__dirname,"approved_v6_512.glb"));if(crypto.createHash("sha256").update(src).digest("hex")!=="39288c756f1af12fbe1dc56af60bbf6e7a5be78df967500a2e723560b86266d3")throw Error("source hash");const result=bake(src);fs.writeFileSync(process.argv[3]||path.join(__dirname,"../../voxel3d/data/iz_avcisi_v6_preview.zip"),result.zip);console.log("C05_V6_PREVIEW_BAKE_OK",result.manifest.frames,result.zip.length);
