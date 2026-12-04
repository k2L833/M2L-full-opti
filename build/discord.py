"""Annonce une nouvelle version de M2L Opti sur Discord (webhook). made by vxng
Usage : DISCORD_WEBHOOK=... python3 build/discord.py 1.4.0 owner/repo
"""
import json
import os
import sys
import urllib.request

version, repo = sys.argv[1], sys.argv[2]
hook = os.environ.get("DISCORD_WEBHOOK", "").strip()
if not hook:
    print("Pas de webhook Discord : annonce ignorée.")
    sys.exit(0)

notes = ""
path = os.path.join(os.path.dirname(__file__), "notes", f"{version}.md")
if os.path.exists(path):
    with open(path, encoding="utf-8") as f:
        notes = f.read().strip()
    notes = notes.replace("made by vxng", "").strip()
if len(notes) > 1800:
    notes = notes[:1790].rsplit("\n", 1)[0] + "\n…"

page = f"https://github.com/{repo}/releases/tag/v{version}"
dl = f"https://github.com/{repo}/releases/download/v{version}/M2L.Opti.Setup.{version}.exe"
payload = {
    "username": "M2L Opti",
    "embeds": [{
        "title": f"⚡ M2L Opti {version} est disponible",
        "url": page,
        "description": (notes or "Nouvelle version disponible.") + f"\n\n**[Télécharger l'installateur]({dl})**\nDéjà installé ? M2L Opti se met à jour tout seul.",
        "color": 0xFF2D6F,
        "footer": {"text": "made by vxng"},
    }],
}
req = urllib.request.Request(hook, data=json.dumps(payload).encode("utf-8"),
                             headers={"Content-Type": "application/json", "User-Agent": "M2L-Opti-Release"})
with urllib.request.urlopen(req, timeout=20) as r:
    print("Annonce Discord envoyée :", r.status)
