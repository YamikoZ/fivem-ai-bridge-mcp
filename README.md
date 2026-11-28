# FiveM AI Bridge (ESX + MCP)

ให้ AI (Claude Code, Claude Desktop, Cursor หรือโปรแกรมอื่นที่รองรับ **MCP**) ดูและทดสอบเซิร์ฟ FiveM ESX ของคุณได้โดยตรง
เช่น ดูผู้เล่นออนไลน์ ดูกระเป๋า เสกไอเทมหรือเงินไว้ทดสอบ ตั้งงาน วาร์ป รีสตาร์ทสคริปต์ และอ่าน log ของเซิร์ฟและของเกม

> English summary: [ด้านล่าง](#english)

```
AI (Claude Code ฯลฯ) ──stdio──> mcp-server (Node.js) ──HTTP 127.0.0.1──> ai_bridge (FiveM resource) ──> ESX
                                      └── อ่าน fxserver.log / CitizenFX_log จากดิสก์
```

| โฟลเดอร์ / ไฟล์ | คืออะไร |
|---|---|
| `ai_bridge/` | สคริปต์ FiveM ใส่ในโฟลเดอร์ `resources` ของเซิร์ฟ |
| `mcp-server/` | ตัวกลาง MCP (Node.js) ที่ AI เรียกใช้ |
| `.mcp.example.json` | ตัวอย่างไฟล์ตั้งค่า MCP |
| `secrets.example.cfg` | ตัวอย่างการตั้งโทเคน |

---

## ⚠️ อ่านก่อน: ความปลอดภัย

ai_bridge = **สิทธิ์แอดมินเต็มตัว** (เสกเงิน, ให้ยศ admin, เตะคน, สั่งคำสั่ง console อะไรก็ได้)

- ใช้กับ **เซิร์ฟทดสอบหรือเซิร์ฟของตัวเอง** เท่านั้น
- bridge รับเฉพาะการเชื่อมต่อจาก **เครื่องเดียวกัน (127.0.0.1)** และต้องมีโทเคนถูกต้อง
- **ห้ามแชร์หรืออัปโหลด `secrets.cfg`** หรือโทเคนของคุณ ใครได้ไปและเข้าเครื่องเซิร์ฟได้ = คุมเซิร์ฟได้
- AI จะลงมือจริงในเซิร์ฟจริง ควรอ่านคำสั่งที่ AI จะทำก่อนกดอนุญาตเสมอ

---

## สิ่งที่ต้องมี

| สิ่งที่ต้องมี | หมายเหตุ |
|---|---|
| เซิร์ฟ FiveM + **ESX Legacy** (ทดสอบกับ 1.16.x) | ต้องเป็น ESX รุ่นใหม่ที่มี `ESX.SecureNetEvent` และ `ESX.AwaitClientCallback` เซิร์ฟ QBCore หรือ standalone ใช้ไม่ได้ |
| **Node.js 18 ขึ้นไป** | สำหรับรัน `mcp-server` |
| โปรแกรม AI ที่รองรับ MCP | เช่น [Claude Code](https://claude.com/claude-code), Claude Desktop, Cursor |
| AI กับเซิร์ฟ **อยู่เครื่องเดียวกัน** | ถ้าเซิร์ฟอยู่บน VPS ต้องรัน AI บน VPS นั้นด้วย |

ไม่บังคับ (เครื่องมือบางตัวจะใช้ไม่ได้ถ้าไม่มี แต่ตัวอื่นยังใช้ได้ปกติ):
- `esx_death` สำหรับ `revive`
- `esx_inventory` สำหรับ `client_action open_inventory`
- `chat` สำหรับ `announce`
- `txAdmin` ถ้าจะให้ AI รีสตาร์ทเซิร์ฟได้ (คำสั่ง `quit` ปิดเซิร์ฟ แล้ว txAdmin เปิดให้ใหม่ ถ้าไม่ใช้ txAdmin เซิร์ฟจะดับไปเลย)

---

## วิธีติดตั้ง

### 1. ใส่สคริปต์ในเซิร์ฟ
คัดลอกโฟลเดอร์ `ai_bridge` ไปไว้ใน `resources` ของเซิร์ฟ (เช่น `resources/[tools]/ai_bridge`)

### 2. ตั้งโทเคน
สร้างไฟล์ `secrets.cfg` ไว้ข้าง `server.cfg` (ดู `secrets.example.cfg`):

```cfg
set ai_bridge_token "ใส่ตัวอักษรสุ่มยาวอย่างน้อย 24 ตัว"
```

สร้างโทเคนสุ่มได้ด้วย PowerShell:
```powershell
-join ((48..57)+(65..90)+(97..122) | Get-Random -Count 40 | % {[char]$_})
```

### 3. แก้ `server.cfg`
```cfg
exec secrets.cfg                          # ต้องอยู่ก่อน ensure ai_bridge
add_ace resource.ai_bridge command allow  # ให้ AI สั่งคำสั่ง console / รีสตาร์ทสคริปต์ได้
ensure ai_bridge                          # หลัง es_extended
```

เปิดเซิร์ฟ แล้วใน console ต้องเห็นบรรทัดนี้:
```
[ai_bridge] listening on /ai_bridge/rpc (local only)
```
ถ้าเห็น `ai_bridge_token is missing or shorter than 24 chars` แปลว่ายังไม่ได้ตั้งโทเคน หรือ `exec secrets.cfg` อยู่หลัง `ensure ai_bridge`

### 4. ติดตั้ง mcp-server
คัดลอกโฟลเดอร์ `mcp-server` ไปไว้ที่ไหนก็ได้ในเครื่องเดียวกับเซิร์ฟ แล้วรัน:
```bash
cd mcp-server
npm install
```

### 5. ตั้งค่า MCP ให้ AI
คัดลอก `.mcp.example.json` เป็น **`.mcp.json`** ไว้ในโฟลเดอร์ที่คุณเปิด AI (เช่นโฟลเดอร์เซิร์ฟ) แล้ว**แก้ path ทั้ง 3 จุดให้ตรงกับเครื่องคุณ**:

```json
{
  "mcpServers": {
    "fivem-esx": {
      "type": "stdio",
      "command": "node",
      "args": ["C:/FXServer/tools/mcp-server/index.mjs"],
      "env": {
        "FIVEM_BRIDGE_URL": "http://127.0.0.1:30120/ai_bridge/rpc",
        "FIVEM_SECRETS_PATH": "C:/FXServer/txData/MyServer/secrets.cfg",
        "FIVEM_LOG_PATH": "C:/FXServer/txData/default/logs/fxserver.log"
      }
    }
  }
}
```

| ค่า | ต้องตั้งเป็น |
|---|---|
| `args` | path เต็มของ `mcp-server/index.mjs` |
| `FIVEM_BRIDGE_URL` | เปลี่ยน `30120` ถ้าเซิร์ฟใช้พอร์ตอื่น (`endpoint_add_tcp`) |
| `FIVEM_SECRETS_PATH` | path ของ `secrets.cfg` ที่มี `ai_bridge_token` (mcp-server อ่านโทเคนจากไฟล์นี้เอง ไม่ต้องใส่โทเคนใน `.mcp.json`) |
| `FIVEM_LOG_PATH` | log ของเซิร์ฟ ถ้าใช้ txAdmin มักอยู่ที่ `txData/default/logs/fxserver.log` |

ตัวเลือกเพิ่มเติม (ใส่ใน `env`):
| ค่า | ใช้ทำอะไร |
|---|---|
| `FIVEM_BRIDGE_TOKEN` | ใส่โทเคนตรงๆ แทนการอ่านจาก secrets.cfg (ไม่แนะนำ เพราะ `.mcp.json` อาจหลุดไปกับ git) |
| `FIVEM_CLIENT_LOG_DIR` | โฟลเดอร์ log ของตัวเกม ค่าเริ่มต้นคือ `%LOCALAPPDATA%/FiveM/FiveM.app/logs` (Windows) |

> ใช้ path แบบ `/` (เช่น `C:/FXServer/...`) หรือ `\\` ใน JSON อย่าใช้ `\` ตัวเดียว

### 6. เปิด AI
- **Claude Code:** เปิดในโฟลเดอร์ที่มี `.mcp.json` แล้วอนุญาตเซิร์ฟเวอร์ `fivem-esx` เมื่อถูกถาม พิมพ์ `/mcp` เพื่อเช็กว่าเชื่อมต่อแล้ว
- **Claude Desktop / Cursor:** ใส่บล็อก `fivem-esx` เดียวกันในไฟล์ตั้งค่า MCP ของโปรแกรมนั้น

ทดสอบ: พิมพ์บอก AI ว่า *"เช็กสถานะเซิร์ฟ FiveM"* AI ควรเรียก `server_status` และตอบจำนวนผู้เล่นกับจำนวนสคริปต์

---

## วิธีใช้งาน

คุยกับ AI เป็นภาษาธรรมดาได้เลย AI จะเลือกเครื่องมือเอง ตัวอย่าง:

- "ใครออนไลน์อยู่บ้าง แต่ละคนมีเงินเท่าไหร่"
- "ให้ไอเทม bread 5 ชิ้นกับผู้เล่น ID 1 แล้วเช็กว่าน้ำหนักเกินไหม"
- "ตั้งงาน police ระดับ 2 ให้ ID 1"
- "รีสตาร์ท esx_shops แล้วดู log ว่ามี error ไหม"
- "เปิดกระเป๋าในเกมของฉัน แล้วอ่าน F8 ว่ามี error ของ UI ไหม"

### เครื่องมือทั้งหมด

| หมวด | เครื่องมือ |
|---|---|
| ดูข้อมูล | `server_status`, `list_players`, `get_player`, `get_client_state`, `list_items`, `list_jobs`, `list_resources`, `get_events` |
| เงิน / ของ | `give_money`, `remove_money`, `set_money`, `give_item`, `remove_item`, `clear_inventory`, `give_weapon`, `remove_weapon` |
| ผู้เล่น | `set_job`, `set_group`, `teleport`, `revive`, `heal`, `save_player`, `kick` |
| ข้อความ / UI | `notify`, `announce`, `client_action` (`open_inventory`, `close_ui`, `run_client_command`, `console_marker`) |
| เซิร์ฟ | `run_command`, `restart_resource` |
| Log | `read_log` (log เซิร์ฟ), `read_client_log` (F8 ของเกมบนเครื่องนี้) |

ทุกการเรียกจะขึ้นใน console ของเซิร์ฟเป็น `[ai_bridge] OK <action>` หรือ `FAIL` และเก็บไว้ใน `get_events`

### ข้อจำกัดที่ตั้งใจไว้
- ai_bridge **รีสตาร์ทตัวเองไม่ได้** (FXServer จะแครช) ต้องรีสตาร์ทจาก console ของเซิร์ฟเอง
- `quit` / `exit` = รีสตาร์ทเซิร์ฟแบบปลอดภัย: เตือนผู้เล่น → `saveall` → ปิด (txAdmin เปิดใหม่ให้) ปิดความสามารถนี้ได้ด้วย `set ai_bridge_allow_quit 0`
- `read_client_log` อ่านได้เฉพาะเกมที่เปิด**บนเครื่องเดียวกัน** และเป็น Windows เท่านั้น

### ตั้งค่าเสริม (server.cfg / secrets.cfg)
```cfg
set ai_bridge_allow_quit 0                                   # ไม่ให้ AI รีสตาร์ทเซิร์ฟ
set ai_bridge_restart_delay 10                               # เตือนก่อนรีสตาร์ทกี่วินาที
set ai_bridge_restart_message "เซิร์ฟจะรีสตาร์ทใน %d วินาที"  # ข้อความเตือน (%d = วินาที)
```

---

## แก้ปัญหา

| อาการ | สาเหตุ / วิธีแก้ |
|---|---|
| `No bridge token` | `FIVEM_SECRETS_PATH` ผิด หรือในไฟล์ไม่มีบรรทัด `set ai_bridge_token "..."` |
| `Cannot reach FiveM bridge` | เซิร์ฟยังไม่เปิด, `ai_bridge` ยังไม่ start หรือพอร์ตใน `FIVEM_BRIDGE_URL` ผิด |
| `401 invalid token` | โทเคนใน secrets.cfg ไม่ตรงกับที่เซิร์ฟโหลดไว้ แก้แล้วต้องรีสตาร์ทเซิร์ฟ |
| `403 only local connections` | AI ไม่ได้อยู่เครื่องเดียวกับเซิร์ฟ (ตั้งใจไว้เพื่อความปลอดภัย) |
| `503 bridge disabled` | โทเคนสั้นกว่า 24 ตัว หรือ `exec secrets.cfg` อยู่หลัง `ensure ai_bridge` |
| `run_command` ไม่ทำอะไร | ลืม `add_ace resource.ai_bridge command allow` |
| `revive` → `esx_death is not running` | ไม่มี esx_death หรือใช้สคริปต์ตายตัวอื่น |
| `read_log` → `Log file not found` | `FIVEM_LOG_PATH` ผิด |
| สคริปต์กันโปรบล็อก `ai_bridge:client` | ใส่ ai_bridge ในรายการยกเว้นของสคริปต์กันโปรนั้น |

---

<a id="english"></a>
## English

Lets an MCP-capable AI agent (Claude Code, Claude Desktop, Cursor, ...) inspect and test a **FiveM ESX Legacy** server:
players, inventories, money, jobs, teleport, resource restarts, server and game-client logs.

**Install**
1. Copy `ai_bridge/` into your server `resources`.
2. Create `secrets.cfg` (see `secrets.example.cfg`) with `set ai_bridge_token "<24+ random chars>"`.
3. In `server.cfg`: `exec secrets.cfg`, `add_ace resource.ai_bridge command allow`, `ensure ai_bridge` (after es_extended).
4. `cd mcp-server && npm install` (Node.js 18+).
5. Copy `.mcp.example.json` to `.mcp.json` in the folder you open the AI in and fix the three paths
   (`index.mjs`, `secrets.cfg`, `fxserver.log`). The token is read from `secrets.cfg`, not stored in `.mcp.json`.
6. Start your AI client and approve the `fivem-esx` server. Ask it to "check the FiveM server status".

**Security:** the bridge is full admin power. It only accepts connections from 127.0.0.1 with the bearer token, so the AI
must run on the same machine as the server. Never share `secrets.cfg`. Use it on test servers or servers you own.

**Requirements:** ESX Legacy (tested with 1.16.x; needs `ESX.SecureNetEvent` / `ESX.AwaitClientCallback`), Node.js 18+.
Optional: `esx_death` (revive), `esx_inventory` (open_inventory), `chat` (announce), txAdmin (restart via `quit`).

## License
MIT
