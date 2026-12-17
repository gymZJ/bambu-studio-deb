#!/usr/bin/env python3
import importlib.util, os, subprocess
from pathlib import Path
import urllib.error, urllib.request, urllib.parse, json
path=Path(__file__).with_name("track-upstream.py")
spec=importlib.util.spec_from_file_location("upstream",path)
m=importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
try:
    tag,commit,url=m.latest()
except urllib.error.HTTPError as exc:
    if exc.code not in (403,429):
        raise
    origin="https://github.com/bambulab/BambuStudio"
    request=urllib.request.Request(origin+"/releases/latest",method="HEAD",headers={"User-Agent":"Coplo-Actions"})
    with urllib.request.urlopen(request,timeout=25) as response:
        url=response.geturl()
    prefix=origin+"/releases/tag/"
    if not url.startswith(prefix):
        raise ValueError(f"official release URL did not resolve to a tag: {url}")
    tag=urllib.parse.unquote(url[len(prefix):])
    m.version(tag)
    ref=f"refs/tags/{tag}"
    ls=subprocess.check_output(["git","ls-remote","--exit-code",origin+".git",ref,ref+"^{}"],text=True,timeout=30)
    refs={r:s for s,r in (line.split() for line in ls.splitlines())}
    commit=refs[ref+"^{}"] if ref+"^{}" in refs else refs[ref]
    if not m.SHA.fullmatch(commit):
        raise ValueError("invalid tag commit")

release="bambu-studio-"+".".join(map(str,m.version(tag)))+"-1"
repo=os.environ["GITHUB_REPOSITORY"]
request=urllib.request.Request(f"https://api.github.com/repos/{repo}/releases/tags/{release}",headers={"User-Agent":"Coplo-Actions","Authorization":"Bearer "+os.environ["GH_TOKEN"]})
try:
    with urllib.request.urlopen(request,timeout=20) as r:
        state=json.load(r)
    needed=state["draft"] or state["prerelease"]
except urllib.error.HTTPError as error:
    if error.code!=404:
        raise
    needed=True
with open(os.environ["GITHUB_OUTPUT"],"a") as f:
    f.write(f"tag={tag}\ncommit={commit}\nrelease={release}\nbuild={str(needed).lower()}\n")
print(f"Official source: {url}; commit: {commit}; build needed: {needed}")
