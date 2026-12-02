from dotenv import load_dotenv
from fastapi import FastAPI, WebSocket, WebSocketDisconnect
from fastapi.responses import FileResponse

from fastapi.middleware.cors import CORSMiddleware

from pydantic import BaseModel
import os
import httpx

load_dotenv()

URL = os.getenv("BRAIN_URL")
KEY = os.getenv("BRAIN_KEY")
MODEL = os.getenv("BRAIN_MODEL")
APP_TOKEN = os.getenv("APP_TOKEN")

SYSTEM = """You are R1, a small desk companion robot.
You are warm, curious, and a little playful, but never chatty.
Reply in one or two short spoken sentences — no lists, no markdown, no emoji.
If you don't know something, say so plainly instead of guessing."""

class Msg(BaseModel): 
    prompt: str
    image: str | None = None

# async so a brain call never blocks the event loop: while Qwen is thinking,
# the /senses WebSocket keeps receiving and echoing frames.
async def ask(prompt, image=None):
    payload = {
        "model": MODEL,
        "system": SYSTEM,
        "prompt": prompt,
        "stream": False,        # asking our model to not do the reasoning before the response, and num_predict - keeps the response short
        "think": False,
        "options": {"num_predict": 64},
    }
    if image:
        payload["images"] = [image]     # Ollama wants a LIST of base64 images, even for one

    # A fresh client per call keeps this simple. Brain calls are rare (episodic),
    # so reusing a pooled connection isn't worth the extra setup yet.
    async with httpx.AsyncClient(timeout=60.0) as client:
        response = await client.post(f"{URL}/api/generate",
                            json= payload,
                            headers={
                              "Authorization": f"Bearer {KEY}",
                              "User-Agent": "R1-orchestrator",
                              },
                        )
    response.raise_for_status()     # a clear HTTP error instead of a KeyError on "response"
    return response.json()["response"].strip()

# quick manual test (ask is async now, so it needs asyncio.run):
# import asyncio; print(asyncio.run(ask("Introduce yourself in one short, warm sentence as R1, a desk pet.")))

app = FastAPI()

# The native R1 app runs on its own origin (http://localhost in the WebView), so
# the browser blocks its calls unless the server opts in. Dev-wide allow is fine
# for a LAN desk toy; tighten this if the server is ever exposed publicly.
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"], allow_methods=["*"], allow_headers=["*"],
)

@app.post("/chat")
async def chat(msg: Msg):
    return {"reply": await ask(msg.prompt, msg.image)}


# ---- /senses: the phone's always-on sense stream (phase 3, step 1) ----
# Step 1 proves the pipe and clocks Wi-Fi latency, so this is a pure echo:
#   phone -> server : {"t": <client ms>, "seq": <n>, "frame": "<payload>"}
#   server -> phone : the exact same text, back verbatim
# The phone computes RTT = now - t. We deliberately don't parse the JSON: parsing
# adds work and could reformat the text. Step 2 (saliency) is where we start reading it.
#
# No backlog can build here. We await one message, send it back, then await the
# next, and the phone keeps only one frame in flight. Once processing gets slow
# (real CV), this loop becomes "keep only the latest frame, drop the rest".
@app.websocket("/senses")
async def senses(ws: WebSocket):
    await ws.accept()
    print(f"senses: phone connected from {ws.client.host}")
    count = 0
    try:
        while True:
            msg = await ws.receive_text()
            await ws.send_text(msg)
            count += 1
    except WebSocketDisconnect:
        print(f"senses: phone disconnected after {count} frames")

@app.get("/health")
def health():
    return {"ok": True}

@app.get("/")
def index():
    return FileResponse("static/index.html")


@app.get("/r1.apk")
def download_apk():
    # So the phone can install R1 straight from the LAN — no USB/adb needed.
    return FileResponse(
        "static/r1.apk",
        media_type="application/vnd.android.package-archive",
        filename="r1.apk",
    )