#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Daily_FICC_News_Bot — 텔레그램 전송 헬퍼.

이 스킬의 유일한 실제 코드다. 완성된 메시지(HTML)를 받아 Telegram Bot API로
"나에게" DM을 보낸다. 외부 서버·프레임워크 없이 requests만 사용한다.

사용법
------
1) 최초 셋업 (봇 토큰 → chat_id 자동 획득 + 테스트 메시지):
     python send_telegram.py --setup --token 123456:ABC...
   (사전에 @BotFather로 봇을 만들고, 그 봇에게 아무 메시지나 1번 보내야
    chat_id가 잡힌다.)

2) 메시지 전송 (스킬 5단계에서 호출):
     python send_telegram.py path/to/message.txt
     # 또는
     echo "<b>테스트</b>" | python send_telegram.py

시크릿(bot_token, chat_id)은 ../state/telegram.json 에 저장되며 커밋하지 않는다.
"""

import argparse
import json
import sys
import time
from pathlib import Path

import requests

# scripts/ 기준으로 스킬 루트와 시크릿 파일 위치를 잡는다.
SKILL_ROOT = Path(__file__).resolve().parent.parent
SECRET_FILE = SKILL_ROOT / "state" / "telegram.json"

API_BASE = "https://api.telegram.org/bot{token}/{method}"
TELEGRAM_LIMIT = 4096          # Telegram 메시지 최대 길이(문자)
CHUNK_TARGET = 3800            # 여유를 두고 이 길이 근처에서 분할
INTER_MSG_DELAY = 0.6          # 분할 메시지 사이 delay(초)


def _api(token: str, method: str, payload: dict) -> dict:
    """Telegram Bot API 호출. 실패하면 RuntimeError를 던진다."""
    url = API_BASE.format(token=token, method=method)
    try:
        resp = requests.post(url, json=payload, timeout=30)
    except requests.RequestException as e:
        raise RuntimeError(f"네트워크 오류: {e}") from e
    try:
        data = resp.json()
    except ValueError:
        raise RuntimeError(f"HTTP {resp.status_code}: 응답이 JSON이 아님\n{resp.text[:300]}")
    if not data.get("ok"):
        desc = data.get("description", "(설명 없음)")
        raise RuntimeError(f"Telegram 오류 (HTTP {resp.status_code}): {desc}")
    return data["result"]


def load_secret() -> dict:
    if not SECRET_FILE.exists():
        raise SystemExit(
            f"[에러] 시크릿 파일이 없습니다: {SECRET_FILE}\n"
            f"먼저 셋업을 실행하세요:  python {Path(__file__).name} --setup --token <BOT_TOKEN>"
        )
    with SECRET_FILE.open(encoding="utf-8") as f:
        secret = json.load(f)
    if not secret.get("bot_token") or not secret.get("chat_id"):
        raise SystemExit(f"[에러] {SECRET_FILE} 에 bot_token/chat_id가 비어 있습니다. 다시 셋업하세요.")
    return secret


def split_message(text: str) -> list[str]:
    """4096자 제한을 넘으면 문단(\\n\\n) 경계로 나눈다. 그래도 길면 줄 단위, 최후엔 강제 절단."""
    text = text.strip("\n")
    if len(text) <= TELEGRAM_LIMIT:
        return [text]

    chunks: list[str] = []
    buf = ""

    def flush():
        nonlocal buf
        if buf.strip():
            chunks.append(buf.strip("\n"))
        buf = ""

    for para in text.split("\n\n"):
        candidate = para if not buf else buf + "\n\n" + para
        if len(candidate) <= CHUNK_TARGET:
            buf = candidate
            continue
        # 현재 버퍼를 확정하고 새 문단부터 다시 담는다.
        flush()
        if len(para) <= CHUNK_TARGET:
            buf = para
            continue
        # 한 문단 자체가 너무 길면 줄 단위로 쪼갠다.
        for line in para.split("\n"):
            cand2 = line if not buf else buf + "\n" + line
            if len(cand2) <= CHUNK_TARGET:
                buf = cand2
            else:
                flush()
                # 한 줄이 한계를 넘는 극단적 경우: 강제 절단.
                while len(line) > CHUNK_TARGET:
                    chunks.append(line[:CHUNK_TARGET])
                    line = line[CHUNK_TARGET:]
                buf = line
    flush()
    return chunks


def send_message(token: str, chat_id, text: str, parse_mode: str = "HTML") -> None:
    parts = split_message(text)
    total = len(parts)
    for i, part in enumerate(parts, 1):
        payload = {
            "chat_id": chat_id,
            "text": part,
            "parse_mode": parse_mode,
            "disable_web_page_preview": True,
        }
        _api(token, "sendMessage", payload)
        label = f"{i}/{total}" if total > 1 else "1/1"
        print(f"[OK] 메시지 전송 {label} ({len(part)}자)")
        if i < total:
            time.sleep(INTER_MSG_DELAY)


def do_setup(token: str) -> None:
    """getUpdates로 봇에게 마지막으로 말 건 채팅의 chat_id를 찾아 저장하고 테스트 메시지를 보낸다."""
    print("[셋업] getUpdates로 chat_id를 찾는 중...")
    updates = _api(token, "getUpdates", {"timeout": 0})
    chat_id = None
    chat_name = None
    # 가장 최근 업데이트부터 훑어 사람이 보낸 메시지의 chat을 고른다.
    for upd in reversed(updates):
        msg = upd.get("message") or upd.get("edited_message") or upd.get("channel_post")
        if msg and "chat" in msg:
            chat = msg["chat"]
            chat_id = chat["id"]
            chat_name = chat.get("username") or chat.get("first_name") or chat.get("title") or str(chat_id)
            break

    if chat_id is None:
        raise SystemExit(
            "[에러] chat_id를 찾지 못했습니다.\n"
            "  1) 방금 만든 봇을 텔레그램에서 찾아 대화를 열고\n"
            "  2) /start 또는 아무 메시지나 1개 보낸 뒤\n"
            "  3) 이 셋업을 다시 실행하세요."
        )

    SECRET_FILE.parent.mkdir(parents=True, exist_ok=True)
    with SECRET_FILE.open("w", encoding="utf-8") as f:
        json.dump({"bot_token": token, "chat_id": chat_id}, f, ensure_ascii=False, indent=2)
    print(f"[OK] chat_id={chat_id} ({chat_name}) → {SECRET_FILE} 저장 완료")

    send_message(token, chat_id, "✅ <b>FICC 알림 연결 완료</b>\n이제 이 봇으로 매일 마감 요약을 받습니다.")
    print("[OK] 테스트 메시지를 보냈습니다. 폰에서 확인하세요.")


def read_input(path_arg: str | None) -> str:
    if path_arg:
        p = Path(path_arg)
        if not p.exists():
            raise SystemExit(f"[에러] 메시지 파일이 없습니다: {p}")
        return p.read_text(encoding="utf-8")
    # stdin
    data = sys.stdin.read()
    if not data.strip():
        raise SystemExit("[에러] 보낼 메시지가 비어 있습니다 (파일 경로 인자 또는 stdin 필요).")
    return data


def main() -> None:
    parser = argparse.ArgumentParser(description="Daily_FICC_News_Bot 텔레그램 전송 헬퍼")
    parser.add_argument("message_file", nargs="?", help="보낼 메시지 파일 경로 (없으면 stdin)")
    parser.add_argument("--setup", action="store_true", help="봇 토큰으로 chat_id를 잡고 시크릿을 저장")
    parser.add_argument("--token", help="--setup에 쓸 봇 토큰 (123456:ABC...)")
    args = parser.parse_args()

    if args.setup:
        if not args.token:
            raise SystemExit("[에러] --setup 에는 --token <BOT_TOKEN> 이 필요합니다.")
        try:
            do_setup(args.token.strip())
        except RuntimeError as e:
            raise SystemExit(f"[셋업 실패] {e}\n봇 토큰이 맞는지(@BotFather에서 재확인), 봇에게 메시지를 보냈는지 확인하세요.")
        return

    secret = load_secret()
    text = read_input(args.message_file)
    try:
        send_message(secret["bot_token"], secret["chat_id"], text)
    except RuntimeError as e:
        raise SystemExit(f"[전송 실패] {e}\n토큰/chat_id를 확인하거나 --setup 을 다시 실행하세요.")


if __name__ == "__main__":
    main()
