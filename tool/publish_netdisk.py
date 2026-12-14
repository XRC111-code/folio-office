#!/usr/bin/env python3
"""把构建产物上传到网盘公共区（匿名分片上传，5 MB 一片）。

用法：NETDISK_URL=https://host python3 tool/publish_netdisk.py dist/*
"""
import os
import sys
import uuid

import requests

requests.packages.urllib3.disable_warnings()
CHUNK = 5 * 1024 * 1024


def upload(base, path):
    name = os.path.basename(path)
    size = os.path.getsize(path)
    total = max(1, (size + CHUNK - 1) // CHUNK)
    task = uuid.uuid4().hex
    print(f"upload {name} {size / 1048576:.2f} MB ({total} chunks)", flush=True)
    with open(path, "rb") as fh:
        for i in range(total):
            data = fh.read(CHUNK)
            r = requests.post(
                f"{base}/upload_chunk",
                files={"chunk": (name, data, "application/octet-stream")},
                data={
                    "taskId": task,
                    "chunkIndex": str(i),
                    "totalChunks": str(total),
                    "originalName": name,
                    "dir": "",
                    "area": "public",
                },
                verify=False,
                timeout=300,
            )
            if not (r.status_code == 200 and r.json().get("success")):
                raise SystemExit(f"chunk {i} failed: {r.status_code} {r.text[:160]}")
    r = requests.post(
        f"{base}/merge_chunks",
        json={"taskId": task, "originalName": name, "totalChunks": total, "area": "public"},
        verify=False,
        timeout=300,
    )
    print(f"merge {name}: {r.status_code} {r.text[:200]}", flush=True)
    if r.status_code != 200:
        raise SystemExit(1)


def main():
    url = os.environ.get("NETDISK_URL", "").rstrip("/")
    if not url:
        print("NETDISK_URL 未设置，跳过网盘上传")
        return
    base = url + "/api"
    for path in sys.argv[1:]:
        upload(base, path)


if __name__ == "__main__":
    main()
