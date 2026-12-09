#!/usr/bin/env python3
"""
Local HTTP server for Cohere Transcribe 2.0 / 2.0 Nano via mlx-audio (Apple Silicon).
Exposes a minimal API compatible with LocalFlow:
  - GET  /health    -> {"status": "ok", "ready": true, "model": "..."}
  - POST /inference -> multipart/form-data (file, language, transcript_mode, word_timestamps)
                       returns {"text": "...", "segments": [{"start": ..., "end": ..., "text": "..."}], "language": "..."}
"""

import argparse
import email.parser
import email.policy
import json
import os
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any, Dict, List, Optional, Tuple


SUPPORTED_LANGUAGES = {
    "ar", "de", "el", "en", "es", "fr", "it",
    "ja", "ko", "nl", "pl", "pt", "vi", "zh",
}


def safe_log(msg: str) -> None:
    """Writes a log line to stderr without ever raising BrokenPipeError on orphaned pipes."""
    try:
        print(msg, file=sys.stderr, flush=True)
    except (BrokenPipeError, OSError, ValueError):
        pass


class ReusableThreadingHTTPServer(ThreadingHTTPServer):
    allow_reuse_address = True
    daemon_threads = True


class ModelHolder:
    def __init__(self, model_id: str) -> None:
        self.model_id = model_id
        self.model = None
        self.ready = False
        self.error: Optional[str] = None
        self.lock = threading.Lock()

    def load_model(self) -> None:
        try:
            safe_log(f"[cohere-mlx] Cargando modelo {self.model_id}...")
            t0 = time.time()
            from mlx_audio.stt import load
            self.model = load(self.model_id)
            self.ready = True
            dt = time.time() - t0
            safe_log(f"[cohere-mlx] Modelo listo en {dt:.2f}s ({self.model_id})")
        except Exception as exc:
            self.error = str(exc)
            safe_log(f"[cohere-mlx] Error cargando modelo: {exc}")
            raise

    def transcribe(
        self,
        audio_path: str,
        language: str = "auto",
        transcript_mode: str = "clean",
        word_timestamps: bool = True,
    ) -> Dict[str, Any]:
        if not self.ready or self.model is None:
            raise RuntimeError(self.error or "El modelo aún no está cargado")

        lang = (language or "auto").strip().lower()
        if lang != "auto" and lang not in SUPPORTED_LANGUAGES:
            lang = "auto"

        mode = "verbatim" if (transcript_mode or "").strip().lower() == "verbatim" else "clean"

        with self.lock:
            result = self.model.generate(
                audio_path,
                language=lang,
                transcript_mode=mode,
                word_timestamps=word_timestamps,
            )

        text = (getattr(result, "text", None) or "").strip()
        raw_segments = getattr(result, "segments", None) or []
        segments = normalize_segments(raw_segments, text)

        return {
            "text": text,
            "segments": segments,
            "language": lang,
        }


def normalize_segments(raw_segments: Any, fallback_text: str) -> List[Dict[str, Any]]:
    """
    Normalizes mlx-audio Cohere Transcribe 2.0 segments into WhisperSegment-compatible
    chunks: [{"start": float, "end": float, "text": str}].
    If word-level timestamps are present, groups long segments cleanly by pauses / punctuation
    so meeting notes stay readable and chronologically accurate.
    """
    normalized: List[Dict[str, Any]] = []

    if isinstance(raw_segments, list):
        for seg in raw_segments:
            if not isinstance(seg, dict):
                # Support dataclass / object segments too
                seg_text = (getattr(seg, "text", None) or "").strip()
                seg_start = float(getattr(seg, "start", 0.0) or 0.0)
                seg_end = float(getattr(seg, "end", seg_start) or seg_start)
                words = getattr(seg, "words", None)
            else:
                seg_text = (seg.get("text") or "").strip()
                seg_start = float(seg.get("start", 0.0) or 0.0)
                seg_end = float(seg.get("end", seg_start) or seg_start)
                words = seg.get("words")

            if isinstance(words, list) and len(words) > 0:
                grouped = group_words_into_segments(words)
                if grouped:
                    normalized.extend(grouped)
                    continue

            if seg_text:
                normalized.append({
                    "start": round(seg_start, 3),
                    "end": round(seg_end, 3),
                    "text": seg_text,
                })

    if not normalized and fallback_text:
        normalized.append({
            "start": 0.0,
            "end": 0.0,
            "text": fallback_text,
        })

    return normalized


def group_words_into_segments(words: List[Any]) -> List[Dict[str, Any]]:
    """Groups word-level timed tokens into sentence/pause-delimited segments."""
    segments: List[Dict[str, Any]] = []
    cur_words: List[str] = []
    cur_start: Optional[float] = None
    cur_end: float = 0.0

    def flush() -> None:
        nonlocal cur_words, cur_start, cur_end
        if not cur_words:
            return
        text = " ".join(cur_words).strip()
        # Clean stray spaces before punctuation if any
        for punct in (".", ",", "?", "!", ";", ":"):
            text = text.replace(f" {punct}", punct)
        if text:
            segments.append({
                "start": round(cur_start if cur_start is not None else 0.0, 3),
                "end": round(cur_end, 3),
                "text": text,
            })
        cur_words = []
        cur_start = None

    for item in words:
        if isinstance(item, dict):
            w_text = str(item.get("word") or item.get("text") or "").strip()
            w_start = float(item.get("start", cur_end) or 0.0)
            w_end = float(item.get("end", w_start) or w_start)
        else:
            w_text = str(getattr(item, "word", None) or getattr(item, "text", None) or "").strip()
            w_start = float(getattr(item, "start", cur_end) or 0.0)
            w_end = float(getattr(item, "end", w_start) or w_start)

        if not w_text:
            continue

        # Split on a noticeable speech pause (> 1.4s) or very long segment (> 14s)
        if cur_words and cur_start is not None:
            gap = w_start - cur_end
            duration = w_end - cur_start
            if gap > 1.4 or duration > 14.0:
                flush()

        if cur_start is None:
            cur_start = w_start
        cur_words.append(w_text)
        cur_end = max(w_end, w_start)

        # Split cleanly on terminal punctuation once segment has decent length
        if w_text[-1] in ".?!" and cur_start is not None and (cur_end - cur_start) >= 2.5:
            flush()

    flush()
    return segments


def parse_multipart(content_type: str, body: bytes) -> Tuple[Dict[str, str], Optional[bytes], str]:
    """Parses multipart/form-data without deprecated cgi module (Python 3.11-3.13+ safe)."""
    header_bytes = f"Content-Type: {content_type}\r\nMIME-Version: 1.0\r\n\r\n".encode("utf-8")
    msg = email.parser.BytesParser(policy=email.policy.default).parsebytes(header_bytes + body)
    if not msg.is_multipart():
        raise ValueError("Se esperaba multipart/form-data")

    fields: Dict[str, str] = {}
    file_bytes: Optional[bytes] = None
    filename = "audio.wav"

    for part in msg.iter_parts():
        name = part.get_param("name", header="content-disposition")
        if not name:
            continue
        part_filename = part.get_filename()
        payload = part.get_payload(decode=True) or b""
        if name == "file" or part_filename is not None:
            file_bytes = payload
            if part_filename:
                filename = part_filename
        else:
            fields[name] = payload.decode("utf-8", errors="replace").strip()

    return fields, file_bytes, filename


def make_handler(holder: ModelHolder):
    class CohereHandler(BaseHTTPRequestHandler):
        def log_message(self, format: str, *args: Any) -> None:
            # Keep stderr concise for LocalFlow logs
            pass

        def _send_json(self, code: int, payload: Dict[str, Any]) -> None:
            data = json.dumps(payload, ensure_ascii=False).encode("utf-8")
            self.send_response(code)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def do_GET(self) -> None:
            if self.path in ("/", "/health"):
                if holder.ready:
                    self._send_json(200, {
                        "status": "ok",
                        "ready": True,
                        "model": holder.model_id,
                        "pid": os.getpid(),
                        "api_version": 2,
                    })
                elif holder.error:
                    self._send_json(500, {
                        "status": "error",
                        "ready": False,
                        "error": holder.error,
                        "pid": os.getpid(),
                        "api_version": 2,
                    })
                else:
                    self._send_json(503, {
                        "status": "loading",
                        "ready": False,
                        "model": holder.model_id,
                        "pid": os.getpid(),
                        "api_version": 2,
                    })
            else:
                self._send_json(404, {"error": "Not found"})

        def do_POST(self) -> None:
            if self.path not in ("/inference", "/v1/audio/transcriptions"):
                self._send_json(404, {"error": "Not found"})
                return

            if not holder.ready:
                self._send_json(503, {"error": holder.error or "Modelo cargando..."})
                return

            try:
                content_length = int(self.headers.get("Content-Length", "0"))
                content_type = self.headers.get("Content-Type", "")
                body = self.rfile.read(content_length)

                # Fast zero-copy path for local files (avoids uploading large WAVs over HTTP)
                if "application/json" in content_type.lower():
                    payload = json.loads(body.decode("utf-8"))
                    audio_path = str(payload.get("audio_path") or "").strip()
                    if not audio_path or not os.path.isfile(audio_path):
                        self._send_json(400, {"error": f"Archivo de audio no encontrado: {audio_path}"})
                        return
                    language = str(payload.get("language") or "auto")
                    transcript_mode = str(payload.get("transcript_mode") or "clean")
                    word_timestamps = bool(payload.get("word_timestamps", True))
                    output = holder.transcribe(
                        audio_path,
                        language=language,
                        transcript_mode=transcript_mode,
                        word_timestamps=word_timestamps,
                    )
                    self._send_json(200, output)
                    return

                fields, file_bytes, filename = parse_multipart(content_type, body)
                if not file_bytes:
                    self._send_json(400, {"error": "Falta el campo 'file' con el audio"})
                    return

                ext = os.path.splitext(filename)[1] or ".wav"
                tmp_fd, tmp_path = tempfile.mkstemp(prefix="localflow_cohere_", suffix=ext)
                try:
                    with os.fdopen(tmp_fd, "wb") as f:
                        f.write(file_bytes)

                    language = fields.get("language", "auto")
                    transcript_mode = fields.get("transcript_mode", "clean")
                    wt_raw = fields.get("word_timestamps", "true").lower()
                    word_timestamps = wt_raw not in ("0", "false", "no")

                    output = holder.transcribe(
                        tmp_path,
                        language=language,
                        transcript_mode=transcript_mode,
                        word_timestamps=word_timestamps,
                    )
                    self._send_json(200, output)
                finally:
                    try:
                        os.remove(tmp_path)
                    except OSError:
                        pass
            except Exception as exc:
                safe_log(f"[cohere-mlx] Error en /inference: {exc}")
                try:
                    self._send_json(500, {"error": str(exc)})
                except OSError:
                    pass

    return CohereHandler


def start_parent_watchdog(parent_pid: int) -> None:
    """Exits cleanly if the parent LocalFlow process terminates or crashes."""
    if parent_pid <= 1:
        return

    def watch() -> None:
        while True:
            time.sleep(1.5)
            if os.getppid() != parent_pid:
                os._exit(0)
            try:
                os.kill(parent_pid, 0)
            except ProcessLookupError:
                os._exit(0)
            except PermissionError:
                pass

    threading.Thread(target=watch, daemon=True).start()


def main() -> None:
    parser = argparse.ArgumentParser(description="LocalFlow Cohere Transcribe 2.0 MLX Server")
    parser.add_argument("--model", default="mlx-community/cohere-transcribe-2.0-nano-8bit")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8179)
    parser.add_argument("--parent-pid", type=int, default=0)
    args = parser.parse_args()

    start_parent_watchdog(args.parent_pid)

    holder = ModelHolder(args.model)

    # Start HTTP server immediately so /health can report loading vs ready
    server = ReusableThreadingHTTPServer((args.host, args.port), make_handler(holder))

    def load_bg() -> None:
        try:
            holder.load_model()
        except Exception:
            # Keep error visible in /health briefly, then exit so supervisor sees failure
            time.sleep(2.0)
            os._exit(1)

    loader = threading.Thread(target=load_bg, daemon=True)
    loader.start()

    safe_log(f"[cohere-mlx] Escuchando en http://{args.host}:{args.port} (pid={os.getpid()})")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
