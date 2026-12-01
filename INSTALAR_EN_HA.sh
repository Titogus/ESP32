#!/bin/sh
# Instalador de los archivos de Home Assistant para el CYD Proxmox.
# Pegar en el terminal web de Home Assistant y pulsar Enter.
set -e
mkdir -p /config/packages /config/scripts

python3 - <<'PY_MERGE'
import pathlib, re, shutil
p = pathlib.Path('/config/secrets.yaml')
backup = pathlib.Path('/config/secrets.yaml.bak_cyd')
CYD_BLOCK = r"""# Secretos para HOME ASSISTANT. Copiar a /config/secrets.yaml
# NO subir a GitHub.

ha_token: "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJiM2UyMjkyMDQxNDg0Y2EzOGM4MjA4N2VmM2FkZmVmYyIsImlhdCI6MTc5NTQ3ODIxNCwiZXhwIjoyMTEwODM4MjE0fQ.akfMBg0iMkcQCUINjdxh2a7NG8xikUbquzIRS1DSt7k"
proxmox_host_1: "192.168.1.5"
proxmox_host_2: "192.168.2.205"
proxmox_port: "8006"
proxmox_token_id: "pulse-monitor@pam!pantalla"
proxmox_token_secret_1: "f8585869-893b-4bf1-bfe9-26c390b2c33b"
proxmox_token_secret_2: "fcb9b9b7-e273-403f-8fb4-804e22005f5a"
proxmox_auth_header_1: "PVEAPIToken=pulse-monitor@pam!pantalla=f8585869-893b-4bf1-bfe9-26c390b2c33b"
proxmox_auth_header_2: "PVEAPIToken=pulse-monitor@pam!pantalla=fcb9b9b7-e273-403f-8fb4-804e22005f5a"
"""
keys = ['ha_token','proxmox_host_1','proxmox_host_2','proxmox_port','proxmox_token_id','proxmox_token_secret_1','proxmox_token_secret_2','proxmox_auth_header_1','proxmox_auth_header_2']
text = p.read_text(encoding='utf-8') if p.exists() else ''
if text and not backup.exists():
    shutil.copy2(p, backup)
lineas = [l for l in text.splitlines() if not re.match(r'^\s*(' + '|'.join(keys) + r')\s*:', l)]
while lineas and not lineas[-1].strip():
    lineas.pop()
p.write_text('\n'.join(lineas + [''] + CYD_BLOCK.splitlines()) + '\n', encoding='utf-8')
print('secrets.yaml actualizado')

# Asegurar que Home Assistant carga la carpeta packages/
pc = pathlib.Path('/config/configuration.yaml')
if pc.exists():
    txt = pc.read_text(encoding='utf-8')
    lineas_cfg = txt.splitlines()
    idx = next((i for i, l in enumerate(lineas_cfg)
                if re.match(r'^homeassistant\s*:', l)), None)
    if idx is None:
        lineas_cfg += ['', 'homeassistant:', '  packages: !include_dir_named packages']
        pc.write_text('\n'.join(lineas_cfg) + '\n', encoding='utf-8')
        print('configuration.yaml: bloque homeassistant/packages anadido')
    else:
        fin = len(lineas_cfg)
        for j in range(idx + 1, len(lineas_cfg)):
            lj = lineas_cfg[j]
            if lj and not lj[0].isspace() and not lj.lstrip().startswith('#'):
                fin = j
                break
        bloque = '\n'.join(lineas_cfg[idx:fin])
        if not re.search(r'^\s+packages\s*:', bloque, re.M):
            lineas_cfg.insert(idx + 1, '  packages: !include_dir_named packages')
            pc.write_text('\n'.join(lineas_cfg) + '\n', encoding='utf-8')
            print('configuration.yaml: packages anadido bajo homeassistant')
        else:
            print('configuration.yaml: packages ya configurado')
PY_MERGE

cat > /config/packages/proxmox_cyd.yaml <<'EOF_PACKAGE'
# =============================================================================
# HOME ASSISTANT - Package para el CYD ESPHome
# Copiar a: /config/packages/proxmox_cyd.yaml
# Requiere en configuration.yaml:
#   homeassistant:
#     packages: !include_dir_named packages
#
# Consulta Proxmox por REST con el token PVE (pulse-monitor@pam!pantalla).
# El token se lee desde secrets.yaml; NUNCA hardcodeado.
# Expone sensores "cyd_*" que el CYD consume por la API nativa de ESPHome.
#
# NOTA: el detalle de storage se consulta con REST sensors ESTATICOS (uno por
# storage). El antiguo command_line tenia un desfase: al cambiar de slot, el
# template leia el atributo viejo y el CYD veia 0 durante 30 s.
# =============================================================================

rest:
  # ---------------------- R720xd (192.168.1.5) -----------------------------
  - resource: "https://192.168.1.5:8006/api2/json/nodes/R720xd/status"
    scan_interval: 10
    verify_ssl: false
    timeout: 30
    headers:
      Authorization: !secret proxmox_auth_header_1
    sensor:
      - name: "CYD R720 CPU"
        unique_id: cyd_r720_cpu_raw
        value_template: "{{ (value_json.data.cpu | float * 100) | round(1) }}"
        unit_of_measurement: "%"
      - name: "CYD R720 Memoria usada"
        unique_id: cyd_r720_mem_used_raw
        value_template: "{{ value_json.data.memory.used | int }}"
        unit_of_measurement: "B"
      - name: "CYD R720 Memoria total"
        unique_id: cyd_r720_mem_total_raw
        value_template: "{{ value_json.data.memory.total | int }}"
        unit_of_measurement: "B"
      - name: "CYD R720 Uptime"
        unique_id: cyd_r720_uptime_raw
        value_template: "{{ value_json.data.uptime | int }}"
        unit_of_measurement: "s"

  - resource: "https://192.168.1.5:8006/api2/json/nodes/R720xd/storage"
    scan_interval: 30
    verify_ssl: false
    timeout: 30
    headers:
      Authorization: !secret proxmox_auth_header_1
    sensor:
      - name: "CYD R720 Storage IDs"
        unique_id: cyd_r720_storage_ids
        value_template: >-
          {{ value_json.data
             | selectattr('content', 'search', 'images')
             | map(attribute='storage') | join(',') }}

  # Detalle de cada storage del R720xd (URL estatica, sin desfase).
  - resource: "https://192.168.1.5:8006/api2/json/nodes/R720xd/storage/GarcaliaDD/status"
    scan_interval: 15
    verify_ssl: false
    timeout: 30
    headers:
      Authorization: !secret proxmox_auth_header_1
    sensor:
      - name: "CYD R720 ST GarcaliaDD"
        unique_id: cyd_r720_st_garcaliadd
        value_template: "{{ value_json.data.used | int(0) }}"
        unit_of_measurement: "B"
        json_attributes_path: "$.data"
        json_attributes:
          - used
          - total

  - resource: "https://192.168.1.5:8006/api2/json/nodes/R720xd/storage/DD4/status"
    scan_interval: 15
    verify_ssl: false
    timeout: 30
    headers:
      Authorization: !secret proxmox_auth_header_1
    sensor:
      - name: "CYD R720 ST DD4"
        unique_id: cyd_r720_st_dd4
        value_template: "{{ value_json.data.used | int(0) }}"
        unit_of_measurement: "B"
        json_attributes_path: "$.data"
        json_attributes:
          - used
          - total

  - resource: "https://192.168.1.5:8006/api2/json/nodes/R720xd/storage/DD3/status"
    scan_interval: 15
    verify_ssl: false
    timeout: 30
    headers:
      Authorization: !secret proxmox_auth_header_1
    sensor:
      - name: "CYD R720 ST DD3"
        unique_id: cyd_r720_st_dd3
        value_template: "{{ value_json.data.used | int(0) }}"
        unit_of_measurement: "B"
        json_attributes_path: "$.data"
        json_attributes:
          - used
          - total

  - resource: "https://192.168.1.5:8006/api2/json/nodes/R720xd/storage/local/status"
    scan_interval: 15
    verify_ssl: false
    timeout: 30
    headers:
      Authorization: !secret proxmox_auth_header_1
    sensor:
      - name: "CYD R720 ST local"
        unique_id: cyd_r720_st_local
        value_template: "{{ value_json.data.used | int(0) }}"
        unit_of_measurement: "B"
        json_attributes_path: "$.data"
        json_attributes:
          - used
          - total

  - resource: "https://192.168.1.5:8006/api2/json/nodes/R720xd/storage/JARVIS/status"
    scan_interval: 15
    verify_ssl: false
    timeout: 30
    headers:
      Authorization: !secret proxmox_auth_header_1
    sensor:
      - name: "CYD R720 ST JARVIS"
        unique_id: cyd_r720_st_jarvis
        value_template: "{{ value_json.data.used | int(0) }}"
        unit_of_measurement: "B"
        json_attributes_path: "$.data"
        json_attributes:
          - used
          - total

  # ---------------------- R620 (192.168.2.205) -----------------------------
  - resource: "https://192.168.2.205:8006/api2/json/nodes/R620/status"
    scan_interval: 10
    verify_ssl: false
    timeout: 30
    headers:
      Authorization: !secret proxmox_auth_header_2
    sensor:
      - name: "CYD R620 CPU"
        unique_id: cyd_r620_cpu_raw
        value_template: "{{ (value_json.data.cpu | float * 100) | round(1) }}"
        unit_of_measurement: "%"
      - name: "CYD R620 Memoria usada"
        unique_id: cyd_r620_mem_used_raw
        value_template: "{{ value_json.data.memory.used | int }}"
        unit_of_measurement: "B"
      - name: "CYD R620 Memoria total"
        unique_id: cyd_r620_mem_total_raw
        value_template: "{{ value_json.data.memory.total | int }}"
        unit_of_measurement: "B"
      - name: "CYD R620 Uptime"
        unique_id: cyd_r620_uptime_raw
        value_template: "{{ value_json.data.uptime | int }}"
        unit_of_measurement: "s"
      # R620 no tiene storages PVE, pero /status expone el rootfs real.
      - name: "CYD R620 RootFS usado"
        unique_id: cyd_r620_rootfs_used_raw
        value_template: "{{ value_json.data.rootfs.used | int(0) }}"
        unit_of_measurement: "B"
      - name: "CYD R620 RootFS total"
        unique_id: cyd_r620_rootfs_total_raw
        value_template: "{{ value_json.data.rootfs.total | int(0) }}"
        unit_of_measurement: "B"

  - resource: "https://192.168.2.205:8006/api2/json/nodes/R620/storage"
    scan_interval: 30
    verify_ssl: false
    timeout: 30
    headers:
      Authorization: !secret proxmox_auth_header_2
    sensor:
      - name: "CYD R620 Storage IDs"
        unique_id: cyd_r620_storage_ids
        value_template: >-
          {{ value_json.data
             | selectattr('content', 'search', 'images')
             | map(attribute='storage') | join(',') }}

# ------------------------------------------------------------------------------
# Sensores derivados: eligen el storage activo segun el slot (input_number).
# El detalle se lee de los REST sensors estaticos, sin command_line ni desfase.
# ------------------------------------------------------------------------------
template:
  - sensor:
      - name: "CYD R720 Storage ID"
        default_entity_id: sensor.cyd_r720_storage_id
        unique_id: cyd_r720_storage_id
        state: >-
          {% set ids = (states('sensor.cyd_r720_storage_ids') | default('', true)).split(',')
                       | select('ne', '') | list %}
          {% set n = ids | length %}
          {{ ids[(states('input_number.cyd_r720_slot') | int(0)) % n] if n > 0 else 'none' }}
      - name: "CYD R620 Storage ID"
        default_entity_id: sensor.cyd_r620_storage_id
        unique_id: cyd_r620_storage_id
        state: >-
          {% set ids = (states('sensor.cyd_r620_storage_ids') | default('', true)).split(',')
                       | select('ne', '') | list %}
          {% set n = ids | length %}
          {{ ids[(states('input_number.cyd_r620_slot') | int(0)) % n] if n > 0 else 'none' }}
      - name: "CYD R720 Storage count"
        default_entity_id: sensor.cyd_r720_storage_count
        unique_id: cyd_r720_storage_count
        state: >-
          {% set ids = (states('sensor.cyd_r720_storage_ids') | default('', true)).split(',')
                       | select('ne', '') | list %}
          {{ ids | length }}
      - name: "CYD R620 Storage count"
        default_entity_id: sensor.cyd_r620_storage_count
        unique_id: cyd_r620_storage_count
        state: >-
          {% set ids = (states('sensor.cyd_r620_storage_ids') | default('', true)).split(',')
                       | select('ne', '') | list %}
          {{ ids | length }}

      # Detalle activo R720xd: mapeo directo del nombre de storage al sensor REST.
      - name: "CYD R720 Storage usado"
        default_entity_id: sensor.cyd_r720_storage_used
        unique_id: cyd_r720_storage_used
        unit_of_measurement: "B"
        state: >-
          {% set sid = states('sensor.cyd_r720_storage_id') %}
          {% set map = {'GarcaliaDD': 'sensor.cyd_r720_st_garcaliadd',
                        'DD4': 'sensor.cyd_r720_st_dd4',
                        'DD3': 'sensor.cyd_r720_st_dd3',
                        'local': 'sensor.cyd_r720_st_local',
                        'JARVIS': 'sensor.cyd_r720_st_jarvis'} %}
          {{ states(map.get(sid, 'none')) | int(0) }}
      - name: "CYD R720 Storage total"
        default_entity_id: sensor.cyd_r720_storage_total
        unique_id: cyd_r720_storage_total
        unit_of_measurement: "B"
        state: >-
          {% set sid = states('sensor.cyd_r720_storage_id') %}
          {% set map = {'GarcaliaDD': 'sensor.cyd_r720_st_garcaliadd',
                        'DD4': 'sensor.cyd_r720_st_dd4',
                        'DD3': 'sensor.cyd_r720_st_dd3',
                        'local': 'sensor.cyd_r720_st_local',
                        'JARVIS': 'sensor.cyd_r720_st_jarvis'} %}
          {{ state_attr(map.get(sid, 'none'), 'total') | int(0) }}

      # R620: Proxmox devuelve data: [] en /storage, pero /status trae rootfs.
      - name: "CYD R620 Storage usado"
        default_entity_id: sensor.cyd_r620_storage_used
        unique_id: cyd_r620_storage_used
        unit_of_measurement: "B"
        state: "{{ states('sensor.cyd_r620_rootfs_usado') | int(0) }}"
      - name: "CYD R620 Storage total"
        default_entity_id: sensor.cyd_r620_storage_total
        unique_id: cyd_r620_storage_total
        unit_of_measurement: "B"
        state: "{{ states('sensor.cyd_r620_rootfs_total') | int(0) }}"

input_number:
  cyd_r720_slot:
    name: "CYD R720 storage slot"
    min: 0
    max: 20
    step: 1
    mode: box
  cyd_r620_slot:
    name: "CYD R620 storage slot"
    min: 0
    max: 20
    step: 1
    mode: box

script:
  cyd_next_r720_slot:
    sequence:
      - service: input_number.set_value
        target:
          entity_id: input_number.cyd_r720_slot
        data:
          value: >-
            {% set ids = (states('sensor.cyd_r720_storage_ids') | default('', true)).split(',')
                         | select('ne', '') | list %}
            {{ ((states('input_number.cyd_r720_slot') | int(0)) + 1)
               % (ids | length if ids | length > 0 else 1) }}
  cyd_next_r620_slot:
    sequence:
      - service: input_number.set_value
        target:
          entity_id: input_number.cyd_r620_slot
        data:
          value: >-
            {% set ids = (states('sensor.cyd_r620_storage_ids') | default('', true)).split(',')
                         | select('ne', '') | list %}
            {{ ((states('input_number.cyd_r620_slot') | int(0)) + 1)
               % (ids | length if ids | length > 0 else 1) }}
  cyd_termo_mas:
    description: "Ajusta el objetivo del termostato del salon sumando delta (grados)."
    fields:
      delta:
        description: "Incremento en grados (por ejemplo 0.5 o -0.5)."
        example: 0.5
        selector:
          number:
            min: -5
            max: 5
            step: 0.5
    sequence:
      - service: climate.set_temperature
        target:
          entity_id: climate.salon_2
        data:
          temperature: >-
            {% set actual = state_attr('climate.salon_2', 'temperature') | float(19.5) %}
            {% set d = delta | float(0) %}
            {% set nuevo = (actual + d) | round(1) %}
            {{ [[nuevo, 7.0] | max, 30.0] | min }}

# ------------------------------------------------------------------------------
# Seguridad y red:
# - HA solo sustituye !secret cuando es el VALOR COMPLETO, por eso se usan
#   cabeceras completas: proxmox_auth_header_1 / _2 (PVEAPIToken=...).
# - HA (192.168.1.110) alcanza el R620 directamente tras autorizar su IP en
#   /etc/default/pveproxy. R720: 192.168.1.5:8006, R620: 192.168.2.205:8006.
# - El CYD tambien consulta ambos nodos por HTTP directo, sin pasar por HA.
# ------------------------------------------------------------------------------
EOF_PACKAGE

cat > /config/scripts/pve_storage_detail.py <<'EOF_SCRIPT'
#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Devuelve un JSON con used/total del storage indicado de un nodo Proxmox.
Helper legacy: ya no se usa; el package usa REST sensors estaticos.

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
EOF_SCRIPT

chmod 644 /config/packages/proxmox_cyd.yaml /config/scripts/pve_storage_detail.py
echo 'OK: archivos instalados. Reinicia Home Assistant desde Ajustes > Sistema > Reiniciar.'