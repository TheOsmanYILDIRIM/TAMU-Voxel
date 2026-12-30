"""Northern Forest only. Public zero-price UI; source archive stays temporary."""
import hashlib,json,pathlib,re,sys,zipfile
from playwright.sync_api import sync_playwright
root,out=map(pathlib.Path,sys.argv[1:3])
root.mkdir(parents=True,exist_ok=True); out.mkdir(parents=True,exist_ok=True)
url="https://hendrik-creates.itch.io/northern-forest-low-poly-nature-pack"
filename="northern-forest-low-poly-nature-pack-v1.zip"
def norm(s): return " ".join(s.lower().split())
def sha(p): return hashlib.sha256(p.read_bytes()).hexdigest()
def terms(s):
    s=norm(s)
    return all(x in s for x in ("commercial projects","modify the assets","distribute the assets as part of your project","redistribute, resell, sublicense or share the assets on their own"))
with sync_playwright() as pw:
    browser=pw.chromium.launch(headless=True)
    page=browser.new_page(accept_downloads=True)
    page.set_default_timeout(30000)
    page.goto(url,wait_until="domcontentloaded")
    body=page.locator("body").inner_text()
    if not terms(body): raise RuntimeError("publisher license changed/ambiguous; no publication")
    page.get_by_text("Download Now",exact=True).first.click()
    free=page.get_by_text(re.compile(r"No thanks.*(download|take me)",re.I)).first
    free.wait_for(state="visible")
    free.click()
    # No count/inner_text before the navigation commits. The filename also
    # appears on the landing page, so wait for the download URL first.
    page.wait_for_url(re.compile(r"https://hendrik-creates\.itch\.io/northern-forest-low-poly-nature-pack/(download|purchase)(?:[/?#].*)?$"),wait_until="domcontentloaded",timeout=30000)
    upload=page.locator(".upload").filter(has_text=filename)
    upload.wait_for(state="visible",timeout=30000)
    if upload.count()!=1: raise RuntimeError("ambiguous filename")
    label=upload.inner_text()
    if filename not in label or re.search(r"\$\s*[1-9]|purchase required|buy now|paid tier",label,re.I): raise RuntimeError("not confirmed free")
    button=upload.locator(".download_btn")
    button.wait_for(state="visible")
    if button.count()!=1: raise RuntimeError("ambiguous download button")
    with page.expect_download(timeout=60000) as event: button.click()
    download=event.value
    if download.suggested_filename.lower()!=filename: raise RuntimeError("unexpected archive name")
    archive=root/filename
    download.save_as(archive)
    browser.close()
if not 4_000_000<=archive.stat().st_size<=9_000_000: raise RuntimeError("unexpected archive size")
target=root/"northern"; target.mkdir(exist_ok=True)
with zipfile.ZipFile(archive) as z:
    if sum(i.file_size for i in z.infolist())>250_000_000: raise RuntimeError("oversized archive")
    for i in z.infolist():
        if not (target/i.filename).resolve().is_relative_to(target.resolve()) or ((i.external_attr>>16)&0o170000)==0o120000: raise RuntimeError("unsafe archive path")
    z.extractall(target)
licenses=[]
for f in sorted(target.rglob("*")):
    if f.is_file() and re.search(r"license|licence|readme|credits|terms",f.name,re.I) and f.suffix.lower() in (".txt",".md",""):
        licenses.append({"path":str(f.relative_to(target)),"sha256":sha(f),"text":f.read_text(errors="replace")[:30000]})
# A conflicting or unrecognized embedded license blocks publication. If no
# embedded license exists, retain the exact authoritative public license
# and report absence; publication remains blocked for human review.
explicit=[x for x in licenses if re.search(r"license|licence|terms",pathlib.Path(x["path"]).name,re.I)]
confirmed=bool(explicit) and all(terms(x["text"]) for x in explicit)
if not explicit and any(terms(x["text"]) for x in licenses): confirmed=True
license_start=body.find("License")
license_text=body[license_start:body.find("More information",license_start)] if license_start>=0 else ""
manifest={"pack":"northern","author":"Hendrik Creates","source":url,"archive_name":filename,"sha256":sha(archive),"bytes":archive.stat().st_size,"license_files":licenses,"publisher_license":license_text.strip(),"publication_license_confirmed":confirmed,"archive_license_status":"matching explicit project distribution terms" if confirmed else "missing or unrecognized embedded terms; no commit"}
(out/"license_manifest.json").write_text(json.dumps([manifest],indent=2,ensure_ascii=False))
print("A3_NORTHERN_DOWNLOAD",archive.stat().st_size,sha(archive),"archive_license_confirmed",confirmed,flush=True)
