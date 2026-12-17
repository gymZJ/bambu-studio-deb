#!/usr/bin/env python3
"""Check official stable Bambu Studio releases, optionally building on NJUST."""
import argparse
import os
import re
import subprocess
from pathlib import Path
import urllib.parse
import urllib.request
import json

ROOT = Path(__file__).resolve().parents[1]
API = "https://api.github.com/repos/bambulab/BambuStudio"
TAG = re.compile(r"v[0-9]+(?:\.[0-9]+){3}")
SHA = re.compile(r"[0-9a-f]{40}")

def github(path):
    req = urllib.request.Request(API + path, headers={"Accept": "application/vnd.github+json", "User-Agent": "Coplo-NJUST-builder"})
    if os.environ.get("GH_TOKEN"):
        req.add_header("Authorization", "Bearer " + os.environ["GH_TOKEN"])
    with urllib.request.urlopen(req, timeout=25) as response:
        return json.load(response)

def version(tag):
    if not TAG.fullmatch(tag):
        raise ValueError(f"unexpected upstream tag: {tag}")
    return tuple(int(x) for x in tag[1:].split("."))

def latest():
    release = github("/releases/latest")
    if release["prerelease"] or release["draft"]:
        raise ValueError("refusing a non-stable release")
    tag = release["tag_name"]
    version(tag)
    obj = github("/git/ref/tags/" + urllib.parse.quote(tag, safe=""))["object"]
    for _ in range(5):
        if not SHA.fullmatch(obj["sha"]):
            raise ValueError("invalid Git object id")
        if obj["type"] == "commit":
            return tag, obj["sha"], release["html_url"]
        if obj["type"] != "tag":
            break
        obj = github("/git/tags/" + obj["sha"])["object"]
    raise ValueError("release tag does not resolve to a commit")
