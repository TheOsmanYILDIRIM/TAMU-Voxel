"""Only public, zero-price downloads. No account, payment, or source redistribution."""
import hashlib, json, pathlib, re, sys, zipfile, urllib.request, traceback
from playwright.sync_api import sync_playwright
ROOT=pathlib.Path(sys.argv[1]); ROOT.mkdir(parents=True,exist_ok=True)
OUT=pathlib.Path(sys.argv[2]); OUT.mkdir(parents=True,exist_ok=True)
PACKS=[
("northern","https://hendrik-creates.itch.io/northern-forest-low-poly-nature-pack","northern-forest-low-poly-nature-pack-v1.zip","Custom commercial; modifications and packaged games allowed; standalone redistribution prohibited."),
("donut","https://donut2d3d.itch.io/low-poly-trees-pack","LowPolyTreesPack.zip","CC0 1.0"),
("riclmbr","https://riclmbr.itch.io/low-poly-trees-pack","LowPolyTreesPack.zip","CC0 1.0"),
("riclmbr_stylized","https://riclmbr.itch.io/low-poly-stylized-trees-pack","LowPolyStylizedTreesPack.zip","CC0 1.0"),
("kaykit","https://kaylousberg.itch.io/kaykit-forest","free","CC0 1.0, free standard only"),
]
FALLBACK=[
("kenney","https://kenney.nl/assets/nature-kit","https://kenney.nl/media/pages/assets/nature-kit/37ac38a37b-1677698939/kenney_nature-kit.zip","CC0 1.0"),
("mint","https://mint.gg/free-stylized-3d-tree-models","https://mint.gg/paper-files/dec650/nature-asset-pack.zip","CC0 1.0"),
]
results=[]
def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()
def extract(p,target):
    with zipfile.ZipFile(p) as z:
        if sum(i.file_size for i in z.infolist())>800_000_000: raise ValueError("archive size")
        for i in z.infolist():
            if not (target/i.filename).resolve().is_relative_to(target.resolve()): raise ValueError("unsafe path")
            if (i.external_attr>>16)&0o170000==0o120000: raise ValueError("symlink")
        z.extractall(target)
def finish(key,url,license,p,body,download_name):
    target=ROOT/key; target.mkdir(exist_ok=True)
    extract(p,target)
    models=[x for x in target.rglob("*") if x.suffix.lower() in (".glb",".gltf",".fbx",".obj",".blend")]
    if not models: raise ValueError("no model files")
    licenses=[]
    for f in target.rglob("*"):
        if f.is_file() and re.search(r"license|licence|readme|credits",f.name,re.I) and f.suffix.lower() in (".txt",".md",""):
            licenses.append({"path":str(f.relative_to(target)),"sha256":sha(f),"text":f.read_text(errors="replace")[:12000]})
    # Public page statements are distinct from license files in archive.
    row={"pack":key,"source":url,"declared_license":license,"archive_name":download_name,"sha256":sha(p),"bytes":p.stat().st_size,"source_formats":{s:sum(x.suffix.lower()==s for x in models) for s in [".glb",".gltf",".fbx",".obj",".blend"]},"license_files":licenses,"page_license_lines":[v.strip() for v in body.splitlines() if re.search(r"license|licence|commercial|CC0|redistribut|royalt|public domain|attribution",v,re.I)][:50]}
    results.append(row); print("A3_DOWNLOAD",json.dumps({k:v for k,v in row.items() if k not in ("license_files","page_license_lines")}),flush=True)
def itch(browser,key,url,filename,license):
    ctx=browser.new_context(accept_downloads=True)
    page=ctx.new_page(); page.set_default_timeout(12000)
    try:
        page.goto(url,wait_until="domcontentloaded",timeout=25000)
        body=page.locator("body").inner_text()
        if not re.search(r"CC0|commercial|public domain",body,re.I): raise ValueError("license statement absent")
        # Use only the public download UI. Never select a priced upload.
        p=ROOT/(key+".zip")
        def click_download(loc):
            with page.expect_download(timeout=35000) as dl: loc.click()
            obj=dl.value; obj.save_as(p)
            return obj.suggested_filename
        if key=="donut":
            loc=page.locator(".upload").filter(has_text=filename).locator(".download_btn")
            if loc.count()==1:
                name=click_download(loc)
            else:
                # The free download button may be on the page without modal.
                loc=page.get_by_role("button",name="Download",exact=True)
                if loc.count()!=1: raise ValueError("cannot identify free file")
                name=click_download(loc)
        else:
            page.get_by_text("Download Now",exact=True).first.click()
            page.get_by_text(re.compile(r"No thanks.*(download|take me)",re.I)).first.click()
            page.wait_for_load_state("domcontentloaded")
            # The purchase page zero-price link leads to a public download page.
            # Select by exact published filename and nearest row, not CSS class
            # assumptions. Reject ambiguity or any priced upload.
            page.wait_for_load_state("domcontentloaded")
            print("A3_FREE_PAGE",key,page.locator("body").inner_text()[:800],flush=True)
            if key=="kaykit":
                target=page.get_by_text(re.compile(r"KayKit.*Forest.*(Free|Standard)|Forest.*(Free|Standard)",re.I))
            else:
                target=page.get_by_text(filename,exact=False)
            eligible=[]
            for i in range(target.count()):
                t=target.nth(i)
                if not t.is_visible(): continue
                for j in range(1,5):
                    row=t.locator("xpath="+"../"*j+".".strip())
                    if row.count()!=1: continue
                    label=row.inner_text()
                    if re.search(r"\\$\\s*[1-9]|purchase required|buy now|paid tier",label,re.I): break
                    controls=row.locator("a,button").filter(has_text=re.compile(r"^\\s*Download\\s*$",re.I))
                    if controls.count()==1 and controls.first.is_visible():
                        eligible.append(controls.first); break
            if not eligible:
                # Only if the expected named free file is the sole download.
                body2=page.locator("body").inner_text()
                controls=page.locator("a,button").filter(has_text=re.compile(r"^\\s*Download\\s*$",re.I))
                if filename.lower() in body2.lower() and controls.count()==1 and controls.first.is_visible() and not re.search(r"\\$\\s*[1-9].*(required|minimum)",body2,re.I):
                    eligible=[controls.first]
            if not eligible: raise ValueError("could not locate published free file")
            name=click_download(eligible[0])
            if key!="kaykit" and name.lower()!=filename.lower(): raise ValueError("unexpected download "+name)
        finish(key,url,license,p,body,name)
    finally: ctx.close()
with sync_playwright() as pw:
    browser=pw.chromium.launch(headless=True)
    for key,url,filename,license in PACKS:
        try: itch(browser,key,url,filename,license)
        except Exception as e:
            results.append({"pack":key,"source":url,"error":str(e)[:700]}); print("A3_DOWNLOAD_BLOCKED",key,str(e)[:500],flush=True)
    browser.close()
for key,url,download,license in FALLBACK:
    if sum("sha256" in r for r in results)>=4: break
    try:
        req=urllib.request.Request(url,headers={"User-Agent":"Mozilla/5.0"})
        body=urllib.request.urlopen(req,timeout=20).read().decode(errors="replace")
        if not re.search(r"CC0|creative commons zero",body,re.I): raise ValueError("license statement absent")
        p=ROOT/(key+".zip")
        with urllib.request.urlopen(urllib.request.Request(download,headers={"User-Agent":"Mozilla/5.0"}),timeout=45) as response: p.write_bytes(response.read(80_000_001))
        if p.stat().st_size>80_000_000: raise ValueError("download too large")
        finish(key,url,license,p,re.sub("<[^>]*>"," ",body),download.rsplit("/",1)[-1])
    except Exception as e:
        results.append({"pack":key,"source":url,"error":str(e)[:700]}); print("A3_DOWNLOAD_BLOCKED",key,str(e)[:500],flush=True)
(OUT/"license_manifest.json").write_text(json.dumps(results,indent=2,ensure_ascii=False))
if sum("sha256" in r for r in results)<3: print("A3_DOWNLOAD_PARTIAL",flush=True)
