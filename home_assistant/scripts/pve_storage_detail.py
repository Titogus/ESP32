#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Devuelve un JSON con used/total del storage indicado de un nodo Proxmox.
Se usa desde el package de Home Assistant (sensor command_line).

Uso: pve_storage_detail.py <host[:puerto]> <node> <storage_id> [clave_secret]

La clave_secret (por defecto proxmox_token_secret) es el NOMBRE de la
clave en /config/secrets.yaml; su valor nunca se pasa por la línea de
comandos. Token ID fijo: pulse-monitor@pam!pantalla
"""
import json
import os
import re
import ssl
import sys
import urllib.request

HOST, NODE, STORAGE = sys.argv[1:4]
SECRET_KEY = sys.argv[4] if len(sys.argv) > 4 else "proxmox_token_secret"
TOKEN_ID = "pulse-monitor@pam!pantalla"
SECRETS = os.environ.get("HA_SECRETS_FILE", "/config/secrets.yaml")


def leer_secret(ruta, clave):
    try:
        with open(ruta, "r", encoding="utf-8") as f:
            texto = f.read()
    except OSError:
        return ""
    patron = r'(?m)^\s*' + re.escape(clave) + r'\s*:\s*["\']?([^"\'\n#]+)'
    m = re.search(patron, texto)
    return m.group(1).strip() if m else ""


SECRET = leer_secret(SECRETS, SECRET_KEY)
URL = (
    "https://{}/api2/json/nodes/{}/storage/{}/status"
    .format(HOST, NODE, STORAGE)
)

out = {"id": STORAGE, "used": 0, "total": 0}
try:
    if not SECRET:
        raise RuntimeError("falta {} en secrets.yaml".format(SECRET_KEY))
    ctx = ssl._create_unverified_context()
    req = urllib.request.Request(
        URL,
        headers={"Authorization": "PVEAPIToken={}={}".format(TOKEN_ID, SECRET)},
    )
    with urllib.request.urlopen(req, context=ctx, timeout=10) as r:
        data = json.loads(r.read().decode("utf-8"))["data"]
    out["used"] = int(data.get("used", 0))
    out["total"] = int(data.get("total", 0))
except Exception as exc:
    out["error"] = str(exc)

sys.stdout.write(json.dumps(out))
