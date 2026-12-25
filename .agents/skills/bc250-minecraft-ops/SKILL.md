---
name: bc250-minecraft-ops
description: Run, troubleshoot and validate the two Minecraft Bedrock servers (BDS, NetherNet transport) on the BC-250, including client-connect debugging and the power-saving stack switcher. Use for anything Minecraft-server related on bc250a.
---

# Minecraft Bedrock server ops (BC-250)

Read `.llm-wiki/pages/minecraft-bedrock.md` first (transport facts, connect
paths, the discovered-entry/initialconnection-145 mystery). Key moves:

- Stack switcher: `./minecraft-stack.sh on|off|status` (servers + Radmin + boot
  autostart + linger). `off` is the power-saving default posture.
- Console (needs sudo, tmux is per-user): `sudo -u minecraft tmux -L
  bedrock-survival capture-pane -p -t survival -S -400 | tail -40` (creative:
  socket `bedrock-creative`, session `creative`).
- Validation without a client: `./validate-bc250.sh [--save]` — NetherNet HTTP
  signaling on loopback/LAN/VPN for both ports is the core health signal.
- Client connect: manual Add Server `<LAN_IP>:19132` (LAN) / `<VPN_IP>:19132`
  (remote) — the Friends-tab discovered entry has a known endpoint bug
  (initialconnection-145). Ports: survival 19132, creative 19134.
- Version discipline: client and BDS must match (BDS 1.26.66.1 at time of
  writing; config.env BDS_VERSION drives fresh installs).
- `online-mode=false` was chosen (private LAN/VPN) so trial/free clients can
  join — flipping back to true requires Xbox-authed clients.
