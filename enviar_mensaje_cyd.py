"""Envia un mensaje al bot de Telegram y lo muestra en la CYD.

Uso:
  python enviar_mensaje_cyd.py "Texto para la CYD"
  python enviar_mensaje_cyd.py --solo-cyd "Texto solo en pantalla"

No hace falta para el funcionamiento normal: la CYD lee Telegram directamente.
Este script es solo para que un agente pueda enviar un mensaje y verlo tambien
en la pantalla, porque getUpdates NO entrega los mensajes enviados por el bot.
"""
import argparse
import asyncio
import re
from pathlib import Path

import requests
from aioesphomeapi import APIClient

BASE = Path(__file__).resolve().parent
SECRETS = BASE / "secrets.yaml"
CYD_HOST = "192.168.1.46"
CYD_PORT = 6053


def secreto(nombre: str) -> str:
    texto = SECRETS.read_text(encoding="utf-8")
    m = re.search(r'^' + re.escape(nombre) + r':\s*"((?:[^"\\]|\\.)*)"', texto, re.M)
    if not m:
        raise RuntimeError(f"Falta {nombre} en secrets.yaml")
    return m.group(1).replace('\\"', '"')


def token_telegram() -> str:
    url = secreto("telegram_url_bot1")
    m = re.search(r'/bot(\d+:[^/]+)/', url)
    if not m:
        raise RuntimeError("No se encontro el token en telegram_url_bot1")
    return m.group(1)


async def mostrar_en_cyd(texto: str) -> None:
    cliente = APIClient(
        CYD_HOST,
        CYD_PORT,
        "",  # La autenticacion por password se retiro en ESPHome 2026.1
        client_info="enviar_mensaje_cyd",
        noise_psk=secreto("api_encryption_key"),
        keepalive=10,
        provide_time=False,
    )
    await cliente.connect(login=False)
    _, servicios = await cliente.list_entities_services()
    servicio = next((s for s in servicios if s.name == "mostrar_mensaje"), None)
    if servicio is None:
        raise RuntimeError("La CYD no expone la accion 'mostrar_mensaje'")
    await cliente.execute_service(servicio, {"texto": texto})
    await cliente.disconnect()


def enviar_telegram(texto: str) -> None:
    token = token_telegram()
    url = f"https://api.telegram.org/bot{token}/sendMessage"
    resp = requests.post(
        url,
        data={"chat_id": secreto("telegram_chat_id"), "text": texto},
        timeout=20,
    )
    data = resp.json()
    if not data.get("ok"):
        raise RuntimeError(f"Telegram: {data}")
    print("Telegram message_id=%s" % data["result"]["message_id"])


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("texto")
    ap.add_argument("--solo-cyd", action="store_true", help="No envia a Telegram")
    args = ap.parse_args()

    if not args.solo_cyd:
        enviar_telegram(args.texto)
    asyncio.run(mostrar_en_cyd(args.texto))
    print("Mostrado en la CYD: %s" % args.texto)


if __name__ == "__main__":
    main()
